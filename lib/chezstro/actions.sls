#!chezscheme
;; chezstro-pfu.2
;; Actions: server functions with validated input, like astro:actions.
;;
;; src/actions.ss:
;;   (define-action 'subscribe
;;     '((email string (min . 3))            ; (name type option ...)
;;       (count integer optional (default . 1))
;;       (plan (one-of "free" "pro"))
;;       (agree boolean))
;;     (lambda (input)                        ; input: alist, already checked
;;       (unless (session-get 'user) (action-error 'unauthorized "log in first"))
;;       `((subscribed . ,(alist-ref input 'email)))))
;;
;; Types: string number integer boolean any (one-of v ...). Options:
;; optional, (default . v), (min . n), (max . n) (length for strings).
;; A schema of #f passes the input through unchecked.
;;
;; Called two ways:
;;   JS:   POST <base>_actions/subscribe with a JSON or form body ->
;;         {"data": ...} or {"error": {"code", "message", "fields"}}
;;         (_chezstro/actions.js wraps it: await actions.subscribe({...}))
;;   Form: (form (@ (method "post") (action ,(action-url 'subscribe))) ...)
;;         posts to the page itself; the action runs first, and the page
;;         reads (action-result 'subscribe).
(library (chezstro actions)
  (export define-action action-error action-result action-url action-endpoint
          current-actions make-action-table action-names
          current-action-result run-action action-json-response form-action-name
          same-origin?)
  (import (chezscheme) (chezstro util) (chezstro context) (chezstro request) (chezstro json))

  ;; name (symbol) -> (schema . handler), filled while src/actions.ss loads
  (define current-actions (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread
  (define (make-action-table) (make-eq-hashtable))
  (define (action-names t) (if t (sort (lambda (a b) (string<? (symbol->string a) (symbol->string b))) (vector->list (hashtable-keys t))) '()))

  (define (valid-name? s)
    (and (symbol? s)
         (let ([cs (string->list (symbol->string s))])
           ;; ASCII, and callable as actions.name from actions.js
           (and (pair? cs)
                (for-all (lambda (c) (or (char<=? #\a (char-downcase c) #\z) (char<=? #\0 c #\9) (memv c '(#\- #\_)))) cs)
                (not (memq s '(then toJSON constructor toString valueOf inspect)))))))

  (define (define-action name schema handler)
    (let ([t (current-actions)])
      (unless t (error 'define-action "actions are defined in src/actions.ss"))
      (unless (valid-name? name) (error 'define-action "an action name is a symbol of ASCII letters, digits, - and _ (and not then, toJSON, constructor, toString, valueOf or inspect)" name))
      (unless (procedure? handler) (error 'define-action "the handler is a procedure of one argument, the input" handler))
      (when schema (for-each check-field-spec schema))
      (when (hashtable-contains? t name) (error 'define-action "action defined twice" name))
      (hashtable-set! t name (cons schema handler))))

  ;; ------------------------------------------------------------ errors

  (define codes
    '((bad-request . 400) (unauthorized . 401) (forbidden . 403) (not-found . 404)
      (method-not-allowed . 405) (conflict . 409) (payload-too-large . 413)
      (unprocessable-content . 422) (too-many-requests . 429) (internal-server-error . 500)))

  (define-condition-type &action-error &error make-action-error-condition action-error-condition?
    (code action-error-code) (fields action-error-fields))

  ;; Stop the action with a status the caller sees, e.g. 'unauthorized.
  (define action-error
    (case-lambda
      [(code message) (action-error code message '())]
      [(code message fields)
       (unless (assq code codes) (error 'action-error (format "code must be one of ~s" (map car codes)) code))
       (unless (string? message) (error 'action-error "message must be a string" message))
       (raise (condition (make-action-error-condition code fields)
                         (make-message-condition message)))]))

  ;; ------------------------------------------------------------ validation

  (define (type-ok? t)
    (or (memq t '(string number integer boolean any))
        (and (pair? t) (eq? (car t) 'one-of) (list? (cdr t)))))

  (define (check-field-spec f)
    (unless (and (list? f) (>= (length f) 2) (symbol? (car f)) (type-ok? (cadr f))
                 (for-all (lambda (o) (or (eq? o 'optional)
                                          (and (pair? o) (eq? (car o) 'default))
                                          (and (pair? o) (memq (car o) '(min max)) (real? (cdr o)))))
                          (cddr f)))
      (error 'define-action "a field is (name type option ...), with type string, number, integer, boolean, any or (one-of v ...), and options optional, (default . v), (min . n), (max . n)" f)))

  (define (field-opt f key) (let ([o (find (lambda (o) (and (pair? o) (eq? (car o) key))) (cddr f))]) (and o (cdr o))))

  ;; p: (name . value as sent), or #f when missing (a JSON false is a
  ;; value). -> (values value error-message-or-#f)
  (define (check-field f p form?)
    (let* ([type (cadr f)]
           [raw (and p (cdr p))]
           [missing? (or (not p) (eq? raw 'null) (and form? (equal? raw "") (not (eq? type 'boolean))))])
      (cond
        [(and missing? (eq? type 'boolean) form?) (values #f #f)]   ; an unticked checkbox
        [missing?
         (cond [(assq 'default (filter pair? (cddr f))) (values (field-opt f 'default) #f)]
               [(memq 'optional (cddr f)) (values #f #f)]
               [else (values #f "required")])]
        [else
         (let-values ([(v err) (coerce type raw form?)])
           (if err
               (values #f err)
               (let ([size (cond [(string? v) (string-length v)] [(real? v) v] [else #f])]
                     [lo (field-opt f 'min)] [hi (field-opt f 'max)])
                 (cond
                   [(and lo size (< size lo)) (values #f (format "must be at least ~a" (if (string? v) (characters lo) lo)))]
                   [(and hi size (> size hi)) (values #f (format "must be at most ~a" (if (string? v) (characters hi) hi)))]
                   [else (values v #f)]))))])))

  (define (characters n) (format "~a character~a" n (if (= n 1) "" "s")))

  (define (coerce type raw form?)
    (case (if (pair? type) 'one-of type)
      [(any) (values raw #f)]
      [(string) (if (string? raw) (values raw #f) (values #f "must be text"))]
      [(number integer)
       ;; JSON's grammar only: no #e, #x, ratios, nan or huge exponents
       (let ([n (cond [(and (string? raw) form?) (json-number (string-trim raw))]
                      [(and (real? raw) (or (exact? raw) (and (not (nan? raw)) (not (infinite? raw))))) raw]
                      [else #f])])
         (cond [(not n) (values #f "must be a number")]
               [(eq? type 'integer) (if (integer? n) (values (exact n) #f) (values #f "must be a whole number"))]
               [else (values n #f)]))]
      [(boolean)
       (cond [(boolean? raw) (values raw #f)]
             [(and form? (member (string-downcase raw) '("on" "true" "1" "yes"))) (values #t #f)]
             [(and form? (member (string-downcase raw) '("" "off" "false" "0" "no"))) (values #f #f)]
             [else (values #f "must be true or false")])]
      [(one-of)
       (let ([choices (cdr type)])
         (cond [(member raw choices) (values raw #f)]
               ;; text matches a symbol choice by name; a form's text matches any choice's printed form
               [(and (string? raw) (find (lambda (c) (or (and (symbol? c) (string=? (symbol->string c) raw))
                                                         (and form? (not (string? c)) (string=? (format "~a" c) raw))))
                                         choices))
                => (lambda (c) (values c #f))]
               [(and (real? raw) (find (lambda (c) (and (real? c) (= c raw))) choices)) => (lambda (c) (values c #f))]
               [else (values #f (format "must be one of ~a" (string-join (map (lambda (c) (format "~a" c)) choices) ", ")))]))]))

  ;; -> (values input-alist fields-errors-alist)
  (define (validate schema input form?)
    (if (not schema)
        (values input '())
        (let loop ([fs schema] [out '()] [errs '()])
          (if (null? fs)
              (values (reverse out) (reverse errs))
              (let* ([f (car fs)]
                     [p (find (lambda (e) (and (pair? e) (eq? (car e) (car f)))) input)])
                (let-values ([(v err) (check-field f p form?)])
                  (if err
                      (loop (cdr fs) out (cons (cons (car f) err) errs))
                      (loop (cdr fs) (cons (cons (car f) v) out) errs))))))))

  ;; ------------------------------------------------------------ running

  ;; The request body as action input: (values alist form?).
  (define (request-input)
    (let ([type (string-downcase (or (request-header "content-type") ""))])
      (cond
        [(string-prefix? "application/json" type)
         (let ([v (guard (c [#t (action-error 'bad-request "the body is not valid JSON")])
                    (string->json (request-body)))])
           (unless (and (list? v) (for-all (lambda (e) (and (pair? e) (symbol? (car e)))) v))
             (action-error 'bad-request "the JSON body must be an object"))
           (values v #f))]
        [(string-prefix? "application/x-www-form-urlencoded" type)
         (values (map (lambda (p) (cons (string->symbol (car p)) (cdr p))) (request-form)) #t)]
        [(equal? (request-body-bytes (current-request)) #vu8()) (values '() #f)]
        [else (action-error 'bad-request "send JSON (application/json) or a form (application/x-www-form-urlencoded)")])))

  ;; Run action name on the current request. -> result alist:
  ;;   ((data . value)) or ((error . ((code . "...") (message . "...") (fields . ...))))
  ;; plus, in the error case, the HTTP status under 'status.
  (define (run-action table name dev?)
    (define (fail code message fields)
      `((error . ((code . ,(symbol->string code)) (message . ,message) (fields . ,fields)))
        (status . ,(cdr (assq code codes)))))
    (let ([entry (and table (hashtable-ref table name #f))])
      (cond
        [(not (same-origin?)) (fail 'forbidden "cross-site action requests are not allowed" '())]
        [(not entry) (fail 'not-found (format "no action named ~a" name) '())]
        [else
         (guard (c [(action-error-condition? c)
                    (fail (action-error-code c) (condition-message c) (action-error-fields c))]
                   [#t (log-line (current-output-port) "  error in action ~a:\n  ~a\n" name (string-replace-all (condition->string c) "\n" "\n  "))   ; chezstro-pfu.7.1
                       (fail 'internal-server-error (if dev? (condition->string c) "the action failed") '())])
           (let-values ([(input form?) (request-input)])
             (let-values ([(input errs) (validate (car entry) input form?)])
               (if (pair? errs)
                   (fail 'bad-request "invalid input" errs)
                   `((data . ,((cdr entry) input)))))))])))

  ;; Browsers send Origin on cross-site POSTs; a mismatch with Host is a
  ;; forged request (CSRF). Requests without Origin (curl, old clients)
  ;; pass unless Sec-Fetch-Site says cross-site.
  ;; The site's own hosts: Host, X-Forwarded-Host (behind a proxy that
  ;; rewrites Host), and the host of (site . "https://...") in the config.
  (define (same-origin?)
    (let ([origin (request-header "origin")] [fetch-site (request-header "sec-fetch-site")])
      (cond
        [(and fetch-site (string=? fetch-site "cross-site")) #f]
        [(not origin) #t]
        [else
         (let ([o (url-host origin)]
               [mine (filter (lambda (x) x)
                             (list (request-header "host")
                                   (let ([f (request-header "x-forwarded-host")])
                                     (and f (string-trim (car (string-split f #\,)))))
                                   (let ([site (config-ref 'site #f)]) (and (string? site) (url-host site)))))])
           (and o (exists (lambda (h) (string-ci=? (strip-default-port o) (strip-default-port h))) mine)))])))

  ;; "https://x.dev:8443/a" -> "x.dev:8443"; #f unless http(s)
  (define (url-host url)
    (let ([rest (cond [(string-prefix? "https://" url) (substring url 8 (string-length url))]
                      [(string-prefix? "http://" url) (substring url 7 (string-length url))]
                      [else #f])])
      (and rest (let ([slash (string-index rest #\/)]) (if slash (substring rest 0 slash) rest)))))

  ;; ":80" and ":443" are what a browser leaves out
  (define (strip-default-port h)
    (cond [(string-suffix? ":80" h) (substring h 0 (- (string-length h) 3))]
          [(string-suffix? ":443" h) (substring h 0 (- (string-length h) 4))]
          [else h]))

  ;; A result as an HTTP response for the JS endpoint. fields is always an
  ;; object, {} when empty.
  (define (action-json-response result)
    (let ([body (guard (c [#t #f])
                  (let ([err (alist-ref result 'error)])
                    (if err
                        (string-append "{\"error\":{\"code\":" (json->string (alist-ref err 'code))
                                       ",\"message\":" (json->string (alist-ref err 'message))
                                       ",\"fields\":" (let ([f (alist-ref err 'fields)]) (if (null? f) "{}" (json->string f))) "}}")
                        (json->string `((data . ,(alist-ref result 'data)))))))])
      (if body
          (response body (alist-ref result 'status 200) '(("Content-Type" . "application/json")))
          (begin (log-line (current-output-port) "  action result can't be written as JSON: ~s\n" (alist-ref result 'data))
                 (response "{\"error\":{\"code\":\"internal-server-error\",\"message\":\"the action's result can't be written as JSON\",\"fields\":{}}}"
                           500 '(("Content-Type" . "application/json")))))))

  ;; ------------------------------------------------------------ pages

  ;; A box holding (name . result) after a form action ran on this request.
  (define current-action-result (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread

  ;; The _action query value of a POST, as a symbol, or #f.
  (define (form-action-name)
    (and (string=? (request-method) "POST")
         (let ([v (request-query "_action")]) (and v (> (string-length v) 0) (string->symbol v)))))

  ;; In a page: the result of action name if this request ran it, else #f.
  (define (action-result name)
    (let ([b (current-action-result)])
      (and b (unbox b) (eq? (car (unbox b)) name)
           (filter (lambda (e) (not (eq? (car e) 'status))) (cdr (unbox b))))))

  ;; For a form's action attribute: post to this page, running the action.
  (define (action-url name)
    (unless (valid-name? name) (error 'action-url "not an action name" name))
    (string-append "?_action=" (symbol->string name)))

  ;; The JSON endpoint, for fetch.
  (define (action-endpoint name)
    (unless (valid-name? name) (error 'action-endpoint "not an action name" name))
    (let ([b (config-ref 'base "/")])
      (string-append (if (string-suffix? "/" b) b (string-append b "/")) "_actions/" (symbol->string name))))
  )
