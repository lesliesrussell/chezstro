#!chezscheme
;; chezstro-px0
;; Requests and responses for on-demand (server-rendered) pages.
;;
;; In a page or endpoint rendered per request:
;;   (request-method) (request-path) (request-url)
;;   (request-query) / (request-query "q")       ; alist / value or #f
;;   (request-header "accept")                   ; case-insensitive
;;   (request-cookie "session")
;;   (request-form) / (request-form "name")      ; urlencoded POST body
;;   (request-body)                              ; body as a string
;;   (set-status! 404) (set-header! "Cache-Control" "no-store")
;;   (set-cookie! "session" "abc" '((max-age . 3600) (http-only . #t)))
;;   (redirect "/login") / (redirect "/x" 301)   ; return it as the page value
;;   (response body [status] [headers])          ; full control, e.g. JSON APIs
;;
;; chezstro-pfu.1: middleware (src/middleware.ss) defines (on-request next):
;;   (next) renders the page and returns its response; (next "/other")
;;   renders another route instead (a rewrite). (sequence mw ...) chains
;;   several. (response-with-header res name value) returns a copy.
(library (chezstro request)
  (export make-request request? request-method* request-path* request-raw-path request-headers* request-body-bytes
          current-request current-response-state make-response-state
          response-state-status response-state-headers
          response-state-status-set!  ; chezstro-pfu.1
          response response? response-status response-body response-headers
          stream-response stream-body? stream-body-proc headers-sent wrap-stream   ; chezstro-2tg.8
          redirect on-demand?
          request-method request-path request-url request-query request-header request-cookie
          request-form request-body set-status! set-header! set-cookie!
          parse-query url-decode url-encode valid-header-value?
          sequence response-with-header)   ; chezstro-pfu.1
  (import (chezscheme) (chezstro util))

  ;; path: decoded, without base; raw-path: as received (with query)
  (define-record-type (request make-request request?)
    (fields (immutable method request-method*)
            (immutable path request-path*)
            (immutable raw-path request-raw-path)
            (immutable headers request-headers*)      ; alist: lowercase string -> string
            (immutable body request-body-bytes)))     ; bytevector

  (define-record-type response-state
    (fields (mutable status) (mutable headers))       ; headers: list of (name . value), in order
    ;; chezstro-pfu.1: status #f until set-status! is called
    (protocol (lambda (new) (lambda () (new #f '())))))

  (define-record-type (response-rec make-response response?)
    (fields (immutable status response-status)
            (immutable headers response-headers)
            (immutable body response-body)))

  (define current-request (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread
  (define current-response-state (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread

  (define (on-demand?) (and (current-request) #t))

  (define (req who)
    (or (current-request)
        (error who "only available in pages rendered on demand: add (define prerender #f) to the page, or set (output . server)")))

  (define (valid-header-value? s)
    (and (string? s) (not (exists (lambda (c) (or (char=? c #\return) (char=? c #\newline) (char=? c #\nul))) (string->list s)))))

  (define (valid-header-name? s)
    (and (string? s) (> (string-length s) 0)
         (for-all (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (memv c (string->list "!#$%&'*+-.^_`|~"))))
                  (string->list s))))

  (define (check-header who name value)
    (unless (valid-header-name? name) (error who "invalid header name" name))
    (unless (valid-header-value? value) (error who "header values may not contain CR, LF or NUL" value))
    ;; chezstro-hxn: the server owns message framing
    (when (member (string-downcase name) '("content-length" "transfer-encoding" "connection" "keep-alive" "upgrade" "trailer"))
      (error who "the server sets this header itself" name)))

  ;; ------------------------------------------------------------ decoding

  (define (hex c) (let ([n (char->integer (char-downcase c))])
                    (cond [(<= 48 n 57) (- n 48)] [(<= 97 n 102) (- n 87)] [else #f])))

  ;; application/x-www-form-urlencoded decoding (+ is a space)
  (define (url-decode s)
    (let ([n (string-length s)])
      (let loop ([i 0] [bytes '()])
        (cond
          [(>= i n) (guard (c [#t s]) (utf8->string (u8-list->bytevector (reverse bytes))))]
          [(char=? (string-ref s i) #\+) (loop (+ i 1) (cons 32 bytes))]
          [(and (char=? (string-ref s i) #\%) (< (+ i 2) n) (hex (string-ref s (+ i 1))) (hex (string-ref s (+ i 2))))
           (loop (+ i 3) (cons (+ (* 16 (hex (string-ref s (+ i 1)))) (hex (string-ref s (+ i 2)))) bytes))]
          [else (loop (+ i 1) (append (reverse (bytevector->u8-list (string->utf8 (string (string-ref s i))))) bytes))]))))

  ;; Percent-encode a query value or path segment (UTF-8; unreserved kept).
  (define (url-encode s)
    (let-values ([(o get) (open-string-output-port)])
      (for-each (lambda (c)
                  (if (and (< (char->integer c) 128) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\- #\. #\_ #\~))))
                      (put-char o c)
                      (for-each (lambda (b) (put-string o (format "%~2,'0X" b))) (bytevector->u8-list (string->utf8 (string c))))))
                (string->list s))
      (get)))

  ;; "a=1&b=x+y" -> (("a" . "1") ("b" . "x y")), in order, repeats kept
  (define (parse-query s)
    (filter (lambda (p) p)
            (map (lambda (pair)
                   (and (not (string=? pair ""))
                        (let ([eq (string-index pair #\=)])
                          (if eq
                              (cons (url-decode (substring pair 0 eq)) (url-decode (substring pair (+ eq 1) (string-length pair))))
                              (cons (url-decode pair) "")))))
                 (string-split s #\&))))

  (define (lookup alist name)
    (let ([p (assoc name alist)]) (and p (cdr p))))

  ;; ------------------------------------------------------------ page API

  (define (request-method) (request-method* (req 'request-method)))
  (define (request-path) (request-path* (req 'request-path)))
  (define (request-url) (request-raw-path (req 'request-url)))

  (define request-query
    (case-lambda
      [() (let* ([raw (request-raw-path (req 'request-query))] [q (string-index raw #\?)])
            (if q (parse-query (substring raw (+ q 1) (string-length raw))) '()))]
      [(name) (lookup (request-query) name)]))

  (define (request-header name)
    (lookup (request-headers* (req 'request-header)) (string-downcase name)))

  (define (request-cookie name)
    (let ([h (request-header "cookie")])
      (and h
           (let loop ([parts (string-split h #\;)])
             (and (pair? parts)
                  (let* ([p (string-trim (car parts))] [eq (string-index p #\=)])
                    (if (and eq (string=? (substring p 0 eq) name))
                        (percent-decode (substring p (+ eq 1) (string-length p)))   ; chezstro-hxn: + is literal
                        (loop (cdr parts)))))))))

  (define (request-body)
    (let ([b (request-body-bytes (req 'request-body))])
      (guard (c [#t (error 'request-body "body is not UTF-8 text")]) (utf8->string b))))

  (define request-form
    (case-lambda
      [() (let ([type (or (request-header "content-type") "")])
            (unless (string-prefix? "application/x-www-form-urlencoded" (string-downcase type))
              (error 'request-form "expected an application/x-www-form-urlencoded body" type))
            (parse-query (request-body)))]
      [(name) (lookup (request-form) name)]))

  (define (state who)
    (req who)
    (let ([st (current-response-state)])
      ;; chezstro-2tg.8: inside a stream's producer
      (when (eq? st headers-sent)
        (error who "the headers were already sent: set status, headers and cookies before returning the stream-response"))
      st))

  (define (set-status! code)
    ;; chezstro-pfu.7.2: 1xx are interim answers, never the final one
    (unless (and (fixnum? code) (<= 200 code 599)) (error 'set-status! "status must be 200-599" code))
    (response-state-status-set! (state 'set-status!) code))

  (define (set-header! name value)
    (check-header 'set-header! name value)
    (let ([st (state 'set-header!)])
      (response-state-headers-set! st
        (append (filter (lambda (h) (not (string-ci=? (car h) name))) (response-state-headers st))
                (list (cons name value))))))

  (define set-cookie!
    (case-lambda
      [(name value) (set-cookie! name value '())]
      [(name value opts)
       (unless (and (valid-header-name? name) (not (string-index name #\=))) (error 'set-cookie! "invalid cookie name" name))
       (let* ([enc (lambda (s) (let-values ([(o get) (open-string-output-port)])
                                 (for-each (lambda (c) (if (or (char-alphabetic? c) (char-numeric? c) (memv c (string->list "-._~!$&'()*+/:<=>?@[]^`{|}")))
                                                           (put-char o c)
                                                           (for-each (lambda (b) (put-string o (format "%~2,'0X" b)))
                                                                     (bytevector->u8-list (string->utf8 (string c))))))
                                           (string->list s))
                                 (get)))]
              [attr (lambda (k v)
                      (case k
                        [(max-age) (format "; Max-Age=~a" v)]
                        [(path domain expires same-site)
                         (unless (valid-header-value? v) (error 'set-cookie! "invalid cookie attribute" k v))
                         (when (string-index v #\;) (error 'set-cookie! "invalid cookie attribute" k v))
                         (format "; ~a=~a" (case k [(path) "Path"] [(domain) "Domain"] [(expires) "Expires"] [else "SameSite"]) v)]
                        [(http-only) (if v "; HttpOnly" "")]
                        [(secure) (if v "; Secure" "")]
                        [else (error 'set-cookie! "unknown cookie option" k)]))]
              [line (apply string-append (string-append name "=" (enc value))
                           (map (lambda (o) (attr (car o) (cdr o)))
                                (if (assq 'path opts) opts (cons '(path . "/") opts))))]
              [st (state 'set-cookie!)])
         (response-state-headers-set! st (append (response-state-headers st) (list (cons "Set-Cookie" line)))))]))

  ;; A complete response a page or endpoint may return as its value.
  (define response
    (case-lambda
      [(body) (response body 200 '())]
      [(body status) (response body status '())]
      [(body status headers)
       (unless (and (fixnum? status) (<= 200 status 599)) (error 'response "status must be 200-599" status))   ; chezstro-pfu.7.2
       (unless (or (string? body) (bytevector? body) (stream-body? body)) (error 'response "body must be a string or bytevector" body))
       (for-each (lambda (h)
                   (unless (and (pair? h) (string? (car h))) (error 'response "headers are (\"Name\" . \"value\") pairs" h))
                   (check-header 'response (car h) (cdr h)))
                 headers)
       (make-response status headers body)]))

;; chezstro-2tg.8
  ;; A response sent in pieces as they are made: (proc send) calls (send x)
  ;; with strings, bytevectors or SXML, and each goes out at once.
  (define-record-type stream-body (fields proc))
  (define headers-sent (string->uninterned-symbol "headers-sent"))
  ;; res with its producer replaced by (wrap producer)
  (define (wrap-stream res wrap)
    (make-response (response-status res) (response-headers res)
                   (make-stream-body (wrap (stream-body-proc (response-body res))))))
  (define stream-response
    (case-lambda
      [(proc) (stream-response proc 200 '())]
      [(proc status) (stream-response proc status '())]
      [(proc status headers)
       (unless (and (procedure? proc) (logbit? 1 (procedure-arity-mask proc)))
         (error 'stream-response "expected a procedure of one argument (send)" proc))
       (response (make-stream-body proc) status headers)]))

  (define redirect
    (case-lambda
      [(url) (redirect url 302)]
      [(url status)
       (unless (memv status '(301 302 303 307 308)) (error 'redirect "status must be 301, 302, 303, 307 or 308" status))
       (unless (valid-header-value? url) (error 'redirect "invalid location" url))
       (make-response status (list (cons "Location" url)) "")]))
  
  ;; chezstro-pfu.1
  ;; Chain middleware: each runs inside the previous one's (next). A rewrite
  ;; (next "/path") in one still runs the rest, then renders "/path".
  (define (sequence . mws)
    (for-each (lambda (m) (unless (procedure? m) (error 'sequence "middleware must be procedures of one argument (next)" m))) mws)
    (lambda (next)
      (let loop ([mws mws] [target #f])
        (if (null? mws)
            (if target (next target) (next))
            ((car mws) (case-lambda
                         [() (loop (cdr mws) target)]
                         [(path) (loop (cdr mws) path)]))))))

  ;; A copy of res with header name set to value (replacing it; Set-Cookie adds).
  (define (response-with-header res name value)
    (unless (response? res) (error 'response-with-header "not a response" res))
    (check-header 'response-with-header name value)
    (make-response (response-status res)
                   (append (if (string-ci=? name "set-cookie")
                               (response-headers res)
                               (filter (lambda (h) (not (string-ci=? (car h) name))) (response-headers res)))
                           (list (cons name value)))
                   (response-body res)))
  )
