#!chezscheme
;; chezstro-pfu.5
;; Typed environment variables, declared in chezstro.config.ss:
;;
;;   (env . ((API_URL string client public)
;;           (API_KEY string secret)
;;           (PORT integer (default . 8080))
;;           (MODE (one-of "dev" "prod") optional)))
;;
;; A variable is (NAME type item ...). Types: string, number, integer,
;; boolean, (one-of v ...). Items: server (the default) or client; secret
;; (the default) or public; optional; (default . v). Client variables must
;; be public: they are written to _chezstro/env.js for island scripts.
;;
;; Values come from the process environment, then from a .env file in the
;; project. They are checked when a build or a server starts, all at once.
(library (chezstro env)
  (export env-get current-env load-env env-secret-values env-client-js
          parse-env-schema parse-dotenv)
  (import (chezscheme) (chezstro util) (chezstro json))

  ;; -> list of (name value spec), or #f when the project declares none
  (define current-env (make-thread-parameter #f))

  (define (env-fail fmt . args)
    (raise (condition (make-error) (make-who-condition 'env)
                      (make-message-condition (apply format fmt args)))))

  ;; ------------------------------------------------------------ schema

  ;; spec: (name type context access optional? default has-default?)
  (define (spec-name s) (vector-ref s 0))
  (define (spec-type s) (vector-ref s 1))
  (define (spec-context s) (vector-ref s 2))
  (define (spec-access s) (vector-ref s 3))
  (define (spec-optional? s) (vector-ref s 4))
  (define (spec-default s) (vector-ref s 5))
  (define (spec-has-default? s) (vector-ref s 6))

  (define (valid-name? n)
    (and (symbol? n)
         (let ([s (symbol->string n)])
           (and (> (string-length s) 0)
                (not (char-numeric? (string-ref s 0)))
                (for-all (lambda (c) (or (char<=? #\A c #\Z) (char<=? #\a c #\z) (char-numeric? c) (char=? c #\_)))
                         (string->list s))))))

  (define (valid-type? t)
    (or (memq t '(string number integer boolean))
        (and (pair? t) (eq? (car t) 'one-of) (list? t) (pair? (cdr t))
             (for-all (lambda (v) (or (string? v) (number? v))) (cdr t)))))

  ;; -> (values specs problems)
  (define (parse-env-schema decls)
    (if (not (list? decls))
        (values '() (list "env must be a list of (NAME type option ...)"))
        (let loop ([ds decls] [specs '()] [problems '()])
          (if (null? ds)
              (values (reverse specs) (reverse problems))
              (let ([d (car ds)])
                (cond
                  [(not (and (list? d) (>= (length d) 2)))
                   (loop (cdr ds) specs (cons (format "env: ~s is not (NAME type option ...)" d) problems))]
                  [(not (valid-name? (car d)))
                   (loop (cdr ds) specs (cons (format "env: ~a is not a valid variable name" (car d)) problems))]
                  [(assq (car d) (map (lambda (s) (cons (spec-name s) s)) specs))
                   (loop (cdr ds) specs (cons (format "env: ~a is declared twice" (car d)) problems))]
                  [(not (valid-type? (cadr d)))
                   (loop (cdr ds) specs (cons (format "env: ~a has unknown type ~s (string, number, integer, boolean or (one-of ...))" (car d) (cadr d)) problems))]
                  [else
                   (let opts ([os (cddr d)] [context 'server] [access #f] [optional? #f] [default #f] [has-default? #f] [bad '()])
                     (cond
                       [(null? os)
                        (let* ([access (or access (if (eq? context 'client) 'public 'secret))]
                               [bad (if (and (eq? context 'client) (eq? access 'secret))
                                        (cons (format "env: ~a can't be both client and secret: client variables are sent to the browser" (car d)) bad)
                                        bad)]
                               [spec (vector (car d) (cadr d) context access optional? default has-default?)]
                               [bad (if (and has-default? (not (default-ok? spec default)))
                                        (cons (format "env: ~a's default ~s is not a ~a" (car d) default (type-name (cadr d))) bad)
                                        bad)])
                          (if (null? bad)
                              (loop (cdr ds) (cons spec specs) problems)
                              (loop (cdr ds) specs (append bad problems))))]
                       [(memq (car os) '(server client)) (opts (cdr os) (car os) access optional? default has-default? bad)]
                       [(memq (car os) '(public secret)) (opts (cdr os) context (car os) optional? default has-default? bad)]
                       [(eq? (car os) 'optional) (opts (cdr os) context access #t default has-default? bad)]
                       [(and (pair? (car os)) (eq? (caar os) 'default)) (opts (cdr os) context access optional? (cdar os) #t bad)]
                       [else (opts (cdr os) context access optional? default has-default?
                                   (cons (format "env: ~a has unknown option ~s (server, client, public, secret, optional, (default . v))" (car d) (car os)) bad))]))]))))))

  (define (type-name t)
    (if (pair? t) (format "one of ~{~s~^, ~}" (cdr t)) (symbol->string t)))

  (define (default-ok? spec v)
    (let ([t (spec-type spec)])
      (case (if (pair? t) 'one-of t)
        [(string) (string? v)]
        [(number) (and (real? v) (exact-or-finite? v))]
        [(integer) (and (integer? v) (exact? v))]
        [(boolean) (boolean? v)]
        [else (and (member v (cdr t)) #t)])))

  (define (exact-or-finite? v) (or (exact? v) (and (not (nan? v)) (not (infinite? v)))))

  ;; text -> (ok? . value)
  (define (coerce spec text)
    (let ([t (spec-type spec)])
      (case (if (pair? t) 'one-of t)
        [(string) (cons #t text)]
        [(number) (let ([n (json-number text)]) (if n (cons #t n) (cons #f #f)))]
        [(integer) (let ([n (json-number text)])
                     (if (and n (integer? n) (exact? n)) (cons #t n) (cons #f #f)))]
        [(boolean) (let ([s (string-downcase (string-trim text))])
                     (cond [(member s '("true" "1" "yes")) (cons #t #t)]
                           [(member s '("false" "0" "no")) (cons #t #f)]
                           [else (cons #f #f)]))]
        [else (let ([hit (find (lambda (v) (if (string? v) (string=? v text) (equal? (json-number text) v))) (cdr t))])
                (if hit (cons #t hit) (cons #f #f)))])))

  ;; ------------------------------------------------------------ .env

  ;; KEY=value lines; `export ` is allowed; # starts a comment line; values
  ;; may be "double quoted" (with \n, \", \\) or 'single quoted' (as is).
  ;; -> alist of (string . string)
  (define (parse-dotenv text)
    (let loop ([lines (string-split text #\newline)] [acc '()])
      (if (null? lines)
          (reverse acc)
          (let* ([l (string-trim (string-trim-cr (car lines)))]
                 [l (if (string-prefix? "export " l) (string-trim (substring l 7 (string-length l))) l)]
                 [eq (string-index l #\=)])
            (if (or (= (string-length l) 0) (char=? (string-ref l 0) #\#) (not eq))
                (loop (cdr lines) acc)
                (let ([k (string-trim (substring l 0 eq))]
                      [v (string-trim (substring l (+ eq 1) (string-length l)))])
                  (loop (cdr lines) (cons (cons k (unquote-value v)) acc))))))))

  (define (string-trim-cr s)
    (if (and (> (string-length s) 0) (char=? (string-ref s (- (string-length s) 1)) #\return))
        (substring s 0 (- (string-length s) 1))
        s))

  (define (unquote-value v)
    (let ([n (string-length v)])
      (cond
        [(and (>= n 2) (char=? (string-ref v 0) #\") (char=? (string-ref v (- n 1)) #\"))
         (let loop ([cs (string->list (substring v 1 (- n 1)))] [acc '()])
           (cond [(null? cs) (list->string (reverse acc))]
                 [(and (char=? (car cs) #\\) (pair? (cdr cs)))
                  (loop (cddr cs) (cons (case (cadr cs) [(#\n) #\newline] [(#\t) #\tab] [else (cadr cs)]) acc))]
                 [else (loop (cdr cs) (cons (car cs) acc))]))]
        [(and (>= n 2) (char=? (string-ref v 0) #\') (char=? (string-ref v (- n 1)) #\'))
         (substring v 1 (- n 1))]
        ;; an unquoted value ends at " #" (an inline comment)
        [else (let ([c (string-contains v " #")]) (if c (string-trim (substring v 0 c)) v))])))

  ;; ------------------------------------------------------------ loading

  ;; -> the resolved env for current-env, or #f when none is declared.
  ;; Every problem is reported together.
  (define (load-env root decls)
    (and decls
         (let-values ([(specs problems) (parse-env-schema decls)])
           (let* ([file (path-join root ".env")]
                  [dotenv (let ([t (and (file-exists? file) (read-file-string file))])
                            (if (string? t) (parse-dotenv t) '()))]   ; an empty file reads as eof
                  [lookup (lambda (name)
                            (let ([v (getenv name)])
                              (if (and v (not (string=? v "")))
                                  v
                                  (let ([p (assoc name dotenv)]) (and p (not (string=? (cdr p) "")) (cdr p))))))])
             (let loop ([ss specs] [acc '()] [problems (reverse problems)])
               (if (null? ss)
                   (if (null? problems)
                       (reverse acc)
                       (env-fail "environment variables:\n  ~a" (string-join (reverse problems) "\n  ")))
                   (let* ([s (car ss)]
                          [name (symbol->string (spec-name s))]
                          [text (lookup name)])
                     (cond
                       [text
                        (let ([r (coerce s text)])
                          (if (car r)
                              (loop (cdr ss) (cons (list (spec-name s) (cdr r) s) acc) problems)
                              (loop (cdr ss) acc (cons (format "~a is ~s, not ~a" name (if (eq? (spec-access s) 'secret) "<secret>" text) (type-name (spec-type s))) problems))))]
                       [(spec-has-default? s) (loop (cdr ss) (cons (list (spec-name s) (spec-default s) s) acc) problems)]
                       [(spec-optional? s) (loop (cdr ss) (cons (list (spec-name s) #f s) acc) problems)]
                       [else (loop (cdr ss) acc
                                   (cons (format "~a is not set (~a, ~a ~a); set it in the environment or in .env"
                                                 name (type-name (spec-type s)) (spec-context s) (spec-access s))
                                         problems))]))))))))

  ;; (env-get 'NAME) -> its value (#f for an unset optional variable)
  (define env-get
    (case-lambda
      [(name) (env-get name #f)]
      [(name default)
       (let ([env (current-env)])
         (unless env (error 'env-get "no variables are declared; add (env . (...)) to chezstro.config.ss" name))
         (let ([e (assq name env)])
           (unless e (error 'env-get "not declared in (env ...)" name))
           (let ([v (cadr e)]) (if (eq? v #f) default v))))]))

  ;; Secret values long enough to look for in built files.
  (define (env-secret-values env)
    (if env
        (filter (lambda (v) (>= (string-length v) 8))
                (map (lambda (e) (let ([v (cadr e)]) (if (string? v) v (format "~a" v))))
                     (filter (lambda (e) (and (eq? (spec-access (caddr e)) 'secret) (cadr e))) env)))
        '()))

  ;; export const NAME = value; for every client variable, or #f when none.
  (define (env-client-js env)
    (let ([client (if env (filter (lambda (e) (eq? (spec-context (caddr e)) 'client)) env) '())])
      (and (pair? client)
           (apply string-append
                  "// Generated by chezstro build from the client variables in (env ...).\n"
                  (map (lambda (e)
                         (format "export const ~a = ~a;\n" (car e)
                                 (let ([v (cadr e)]) (if (eq? v #f) "undefined" (json->string v)))))
                       client))))))
