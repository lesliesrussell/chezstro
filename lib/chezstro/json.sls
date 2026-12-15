#!chezscheme
;; chezstro-jvb
;; Minimal JSON writer, used to serialize island props for the client.
;; Mapping: alist with symbol keys -> object, vector or list -> array,
;; string -> string, number -> number, #t/#f -> true/false, 'null -> null.
(library (chezstro json)
  (export json->string)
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
  )
