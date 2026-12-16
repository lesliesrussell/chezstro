#!chezscheme
;; chezstro-jvb
;; Minimal JSON writer, used to serialize island props for the client.
;; Mapping: alist with symbol keys -> object, vector or list -> array,
;; string -> string, number -> number, #t/#f -> true/false, 'null -> null.
(library (chezstro json)
  (export json->string
          string->json json-number)   ; chezstro-pfu.2
  (import (chezscheme))

  (define (object-alist? x)
    (and (pair? x) (list? x)
         (for-all (lambda (e) (and (pair? e) (symbol? (car e)))) x)))

  (define (write-json-string s p)
    (put-char p #\")
    (string-for-each
      (lambda (c)
        (case c
          [(#\") (put-string p "\\\"")]
          [(#\\) (put-string p "\\\\")]
          [(#\newline) (put-string p "\\n")]
          [(#\return) (put-string p "\\r")]
          [(#\tab) (put-string p "\\t")]
          ;; Keep "</script>" and HTML-significant characters inert inside attributes.
          [(#\<) (put-string p "\\u003c")]
          [(#\>) (put-string p "\\u003e")]
          [(#\&) (put-string p "\\u0026")]
          [else
           (if (< (char->integer c) 32)
               (put-string p (format "\\u~4,'0x" (char->integer c)))
               (put-char p c))]))
      s)
    (put-char p #\"))

  (define (write-json x p)
    (cond
      [(eq? x #t) (put-string p "true")]
      [(eq? x #f) (put-string p "false")]
      [(eq? x 'null) (put-string p "null")]
      [(null? x) (put-string p "[]")]
      [(string? x) (write-json-string x p)]
      [(symbol? x) (write-json-string (symbol->string x) p)]
      [(and (integer? x) (exact? x)) (put-string p (number->string x))]
      [(and (real? x) (or (infinite? x) (nan? x))) (put-string p "null")]
      [(real? x) (put-string p (number->string (inexact x)))]
      [(vector? x) (write-json (vector->list x) p)]
      [(object-alist? x)
       (put-char p #\{)
       (let loop ([es x] [first? #t])
         (unless (null? es)
           (unless first? (put-char p #\,))
           (let ([k (caar es)])
             (write-json-string (if (symbol? k) (symbol->string k) k) p))
           (put-char p #\:)
           (write-json (cdar es) p)
           (loop (cdr es) #f)))
       (put-char p #\})]
      [(list? x)
       (put-char p #\[)
       (let loop ([es x] [first? #t])
         (unless (null? es)
           (unless first? (put-char p #\,))
           (write-json (car es) p)
           (loop (cdr es) #f)))
       (put-char p #\])]
      [else (error 'json->string "cannot serialize value" x)]))

  (define (json->string x)
    (call-with-string-output-port (lambda (p) (write-json x p))))
  
  ;; chezstro-pfu.2
  ;; Parse JSON text with the writer's mapping: object -> alist with symbol
  ;; keys, array -> list, null -> 'null. Raises on anything malformed.
  (define (string->json text)
    (let ([n (string-length text)] [i 0])
      (define (bad what) (error 'string->json (format "invalid JSON: ~a at offset ~a" what i)))
      (define (peek) (and (< i n) (string-ref text i)))
      (define (skip-ws) (let loop () (when (and (< i n) (memv (string-ref text i) '(#\space #\tab #\newline #\return))) (set! i (+ i 1)) (loop))))
      (define (expect c) (skip-ws) (if (eqv? (peek) c) (set! i (+ i 1)) (bad (format "expected ~a" c))))
      (define (literal word value)
        (if (and (<= (+ i (string-length word)) n) (string=? (substring text i (+ i (string-length word))) word))
            (begin (set! i (+ i (string-length word))) value)
            (bad "unknown literal")))
      (define (hex4)
        (unless (<= (+ i 4) n) (bad "short \\u escape"))
        (let ([v (and (for-all (lambda (c) (or (char<=? #\0 c #\9) (char<=? #\a (char-downcase c) #\f)))
                               (string->list (substring text i (+ i 4))))
                      (string->number (substring text i (+ i 4)) 16))])
          (unless v (bad "bad \\u escape"))
          (set! i (+ i 4))
          v))
      (define (parse-string)
        (set! i (+ i 1))
        (let-values ([(o get) (open-string-output-port)])
          (let loop ()
            (let ([c (peek)])
              (cond
                [(not c) (bad "unterminated string")]
                [(char=? c #\") (set! i (+ i 1)) (get)]
                [(char<? c #\space) (bad "control character in string")]
                [(char=? c #\\)
                 (set! i (+ i 1))
                 (let ([e (peek)])
                   (set! i (+ i 1))
                   (case e
                     [(#\") (put-char o #\")] [(#\\) (put-char o #\\)] [(#\/) (put-char o #\/)]
                     [(#\b) (put-char o #\backspace)] [(#\f) (put-char o #\page)]
                     [(#\n) (put-char o #\newline)] [(#\r) (put-char o #\return)] [(#\t) (put-char o #\tab)]
                     [(#\u)
                      (let ([u (hex4)])
                        (cond
                          [(and (<= #xD800 u #xDBFF) (< (+ i 1) n) (char=? (string-ref text i) #\\) (char=? (string-ref text (+ i 1)) #\u))
                           (set! i (+ i 2))
                           (let ([lo (hex4)])
                             (unless (<= #xDC00 lo #xDFFF) (bad "unpaired surrogate"))
                             (put-char o (integer->char (+ #x10000 (* (- u #xD800) #x400) (- lo #xDC00)))))]
                          [(<= #xD800 u #xDFFF) (bad "unpaired surrogate")]
                          [else (put-char o (integer->char u))]))]
                     [else (bad "bad escape")]))
                 (loop)]
                [else (put-char o c) (set! i (+ i 1)) (loop)])))))
      (define (parse-number)
        (let ([start i])
          (let loop () (when (and (< i n) (memv (string-ref text i) (string->list "+-0123456789.eE"))) (set! i (+ i 1)) (loop)))
          (let ([v (json-number (substring text start i))])
            (unless v (bad "bad number"))
            v)))
      (define (parse-value depth)
        (when (> depth 200) (bad "nested too deeply"))
        (skip-ws)
        (let ([c (peek)])
          (cond
            [(not c) (bad "unexpected end")]
            [(char=? c #\{)
             (set! i (+ i 1)) (skip-ws)
             (if (eqv? (peek) #\})
                 (begin (set! i (+ i 1)) '())
                 (let loop ([acc '()])
                   (skip-ws)
                   (unless (eqv? (peek) #\") (bad "expected a key"))
                   (let ([k (string->symbol (parse-string))])
                     (expect #\:)
                     (let ([acc (cons (cons k (parse-value (+ depth 1))) acc)])
                       (skip-ws)
                       (case (peek)
                         [(#\,) (set! i (+ i 1)) (loop acc)]
                         [(#\}) (set! i (+ i 1)) (reverse acc)]
                         [else (bad "expected , or }")])))))]
            [(char=? c #\[)
             (set! i (+ i 1)) (skip-ws)
             (if (eqv? (peek) #\])
                 (begin (set! i (+ i 1)) '())
                 (let loop ([acc '()])
                   (let ([acc (cons (parse-value (+ depth 1)) acc)])
                     (skip-ws)
                     (case (peek)
                       [(#\,) (set! i (+ i 1)) (loop acc)]
                       [(#\]) (set! i (+ i 1)) (reverse acc)]
                       [else (bad "expected , or ]")]))))]
            [(char=? c #\") (parse-string)]
            [(char=? c #\t) (literal "true" #t)]
            [(char=? c #\f) (literal "false" #f)]
            [(char=? c #\n) (literal "null" 'null)]
            [else (parse-number)])))
      (let ([v (parse-value 0)])
        (skip-ws)
        (unless (= i n) (bad "trailing text"))
        v)))
  
  ;; chezstro-pfu.2
  ;; A number in JSON's grammar, -?(0|[1-9]d*)(.d+)?([eE][+-]?d+)?, else #f.
  ;; At most 400 characters and a 4-digit exponent, so no input can build a
  ;; huge bignum; integers are exact, the rest inexact and finite.
  (define (json-number s)
    (let ([n (string-length s)])
      (define (digits i) (let loop ([j i]) (if (and (< j n) (char<=? #\0 (string-ref s j) #\9)) (loop (+ j 1)) j)))
      (and (<= 1 n 400)
           (let* ([i (if (char=? (string-ref s 0) #\-) 1 0)]
                  [int-end (digits i)])
             (and (> int-end i)
                  (or (= int-end (+ i 1)) (not (char=? (string-ref s i) #\0)))
                  (let* ([frac-end (if (and (< int-end n) (char=? (string-ref s int-end) #\.))
                                       (let ([e (digits (+ int-end 1))]) (and (> e (+ int-end 1)) e))
                                       int-end)])
                    (and frac-end
                         (let* ([exp-end (if (and (< frac-end n) (memv (string-ref s frac-end) '(#\e #\E)))
                                             (let* ([j (+ frac-end 1)]
                                                    [j (if (and (< j n) (memv (string-ref s j) '(#\+ #\-))) (+ j 1) j)]
                                                    [e (digits j)])
                                               (and (> e j) (<= (- e j) 4) e))
                                             frac-end)])
                           (and exp-end (= exp-end n)
                                (let ([v (if (= frac-end int-end exp-end)
                                             (string->number s 10)
                                             (inexact (string->number s 10)))])
                                  (and v (real? v) (or (exact? v) (and (not (nan? v)) (not (infinite? v))))
                                       v)))))))))))
  )
