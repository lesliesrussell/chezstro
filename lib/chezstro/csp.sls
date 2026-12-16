#!chezscheme
;; chezstro-ui2.8
;; Content-Security-Policy for built pages, as Astro's csp option: a
;; <meta http-equiv="content-security-policy"> whose script-src and
;; style-src allow the site's own files and, by SHA-256 hash, exactly the
;; inline <script> and <style> elements of that page.
(library (chezstro csp)
  (export sha256 base64-encode csp-meta csp-setting)
  (import (chezscheme) (chezstro util))

  ;; ------------------------------------------------------------ SHA-256
  (define k256
    '#(#x428a2f98 #x71374491 #xb5c0fbcf #xe9b5dba5 #x3956c25b #x59f111f1 #x923f82a4 #xab1c5ed5
       #xd807aa98 #x12835b01 #x243185be #x550c7dc3 #x72be5d74 #x80deb1fe #x9bdc06a7 #xc19bf174
       #xe49b69c1 #xefbe4786 #x0fc19dc6 #x240ca1cc #x2de92c6f #x4a7484aa #x5cb0a9dc #x76f988da
       #x983e5152 #xa831c66d #xb00327c8 #xbf597fc7 #xc6e00bf3 #xd5a79147 #x06ca6351 #x14292967
       #x27b70a85 #x2e1b2138 #x4d2c6dfc #x53380d13 #x650a7354 #x766a0abb #x81c2c92e #x92722c85
       #xa2bfe8a1 #xa81a664b #xc24b8b70 #xc76c51a3 #xd192e819 #xd6990624 #xf40e3585 #x106aa070
       #x19a4c116 #x1e376c08 #x2748774c #x34b0bcb5 #x391c0cb3 #x4ed8aa4a #x5b9cca4f #x682e6ff3
       #x748f82ee #x78a5636f #x84c87814 #x8cc70208 #x90befffa #xa4506ceb #xbef9a3f7 #xc67178f2))
  (define-syntax u32 (syntax-rules () [(_ x) (logand x #xffffffff)]))
  (define (rotr x n) (u32 (logor (ash x (- n)) (ash x (- 32 n)))))

  ;; bytevector -> 32-byte bytevector
  (define (sha256 msg)
    (let* ([len (bytevector-length msg)]
           [total (* 64 (quotient (+ len 9 63) 64))]
           [m (make-bytevector total 0)]
           [h (vector #x6a09e667 #xbb67ae85 #x3c6ef372 #xa54ff53a #x510e527f #x9b05688c #x1f83d9ab #x5be0cd19)]
           [w (make-vector 64 0)])
      (bytevector-copy! msg 0 m 0 len)
      (bytevector-u8-set! m len #x80)
      (bytevector-u64-set! m (- total 8) (* 8 len) (endianness big))
      (do ([off 0 (+ off 64)]) ((= off total))
        (do ([i 0 (+ i 1)]) ((= i 16)) (vector-set! w i (bytevector-u32-ref m (+ off (* 4 i)) (endianness big))))
        (do ([i 16 (+ i 1)]) ((= i 64))
          (let* ([a (vector-ref w (- i 15))] [b (vector-ref w (- i 2))]
                 [s0 (logxor (rotr a 7) (rotr a 18) (ash a -3))]
                 [s1 (logxor (rotr b 17) (rotr b 19) (ash b -10))])
            (vector-set! w i (u32 (+ (vector-ref w (- i 16)) s0 (vector-ref w (- i 7)) s1)))))
        (let loop ([i 0] [a (vector-ref h 0)] [b (vector-ref h 1)] [c (vector-ref h 2)] [d (vector-ref h 3)]
                   [e (vector-ref h 4)] [f (vector-ref h 5)] [g (vector-ref h 6)] [hh (vector-ref h 7)])
          (if (= i 64)
              (for-each (lambda (j x) (vector-set! h j (u32 (+ (vector-ref h j) x))))
                        '(0 1 2 3 4 5 6 7) (list a b c d e f g hh))
              (let* ([S1 (logxor (rotr e 6) (rotr e 11) (rotr e 25))]
                     [ch (logxor (logand e f) (logand (logxor e #xffffffff) g))]
                     [t1 (u32 (+ hh S1 ch (vector-ref k256 i) (vector-ref w i)))]
                     [S0 (logxor (rotr a 2) (rotr a 13) (rotr a 22))]
                     [maj (logxor (logand a b) (logand a c) (logand b c))]
                     [t2 (u32 (+ S0 maj))])
                (loop (+ i 1) (u32 (+ t1 t2)) a b c (u32 (+ d t1)) e f g)))))
      (let ([out (make-bytevector 32)])
        (do ([j 0 (+ j 1)]) ((= j 8) out)
          (bytevector-u32-set! out (* 4 j) (vector-ref h j) (endianness big))))))

  (define b64 "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")
  ;; standard, padded base64
  (define (base64-encode bv)
    (let ([n (bytevector-length bv)])
      (let-values ([(out get) (open-string-output-port)])
        (do ([i 0 (+ i 3)]) ((>= i n) (get))
          (let* ([b0 (bytevector-u8-ref bv i)]
                 [b1 (if (< (+ i 1) n) (bytevector-u8-ref bv (+ i 1)) 0)]
                 [b2 (if (< (+ i 2) n) (bytevector-u8-ref bv (+ i 2)) 0)]
                 [x (logor (ash b0 16) (ash b1 8) b2)])
            (put-char out (string-ref b64 (logand (ash x -18) 63)))
            (put-char out (string-ref b64 (logand (ash x -12) 63)))
            (put-char out (if (< (+ i 1) n) (string-ref b64 (logand (ash x -6) 63)) #\=))
            (put-char out (if (< (+ i 2) n) (string-ref b64 (logand x 63)) #\=)))))))

  ;; the browser hashes the text after the parser turned CRLF and CR into LF
  (define (hash-source text)
    (let* ([t (string-replace-all text "\r\n" "\n")] [t (string-replace-all t "\r" "\n")])
      (string-append "'sha256-" (base64-encode (sha256 (string->utf8 t))) "'")))

  ;; ------------------------------------------------------------ settings
  ;; (csp . #t), or an alist:
  ;;   (directives . ("img-src 'self' https://img.example" ...))  more directives
  ;;   (script-resources . ("'self'" "https://cdn.example"))      replaces 'self'
  ;;   (style-resources . ("'self'"))
  ;;   (script-hashes . ("sha256-...")) (style-hashes . (...))   more hashes
  ;; -> alist, or #f when off
  (define keys '(directives script-resources style-resources script-hashes style-hashes algorithm))
  (define (csp-setting c)
    (define (bad fmt . args) (raise (condition (make-error) (make-who-condition 'csp) (make-message-condition (apply format fmt args)))))
    (define (hash? h)
      (let ([h (if (and (string-prefix? "'" h) (string-suffix? "'" h) (> (string-length h) 1)) (substring h 1 (- (string-length h) 1)) h)])
        (exists (lambda (a)
                  (and (string-prefix? a h) (> (string-length h) (string-length a))
                       (for-all (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\+ #\/ #\= #\- #\_))))
                                (string->list (substring h (string-length a) (string-length h))))))
                '("sha256-" "sha384-" "sha512-"))))
    (cond
      [(not c) #f]
      [(eq? c #t) '()]
      [(and (list? c) (for-all pair? c))
       (for-each
         (lambda (e)
           (when (and (eq? (car e) 'strict-dynamic) (cdr e))
             (bad "csp: strict-dynamic isn't supported: it turns 'self' off, and chezstro's scripts load from files"))
           (unless (or (memq (car e) keys) (eq? (car e) 'strict-dynamic)) (bad "csp: unknown key ~a (there are ~a)" (car e) (string-join (map symbol->string keys) ", ")))
           (case (car e)
             [(strict-dynamic) (void)]
             [(algorithm) (unless (member (cdr e) '("sha256" sha256 "SHA-256"))
                            (bad "csp: algorithm can only be \"sha256\""))]
             [else (unless (and (list? (cdr e)) (for-all string? (cdr e)))
                     (bad "csp: ~a is a list of strings" (car e)))])
           (when (memq (car e) '(script-hashes style-hashes))
             (for-each (lambda (h) (unless (hash? h) (bad "csp: ~s in ~a isn't a hash like \"sha256-...\"" h (car e)))) (cdr e)))
           (when (eq? (car e) 'directives)
             (for-each (lambda (d)
                         (when (string-index d #\;) (bad "csp: one directive per string, without ; (~s)" d))
                         (when (string=? (string-trim d) "") (bad "csp: an empty directive"))
                         (let ([name (string-downcase (car (string-split (string-trim d) #\space)))])
                           (when (or (string-prefix? "script-src" name) (string-prefix? "style-src" name))
                             (bad "csp: ~a would override chezstro's hashes: set script-resources, style-resources and their hashes instead" name))
                           (when (member name '("frame-ancestors" "report-uri" "sandbox"))
                             (bad "csp: ~a doesn't work in a <meta> policy: send it as a header" name))))
                       (cdr e))))
         c)
       c]
      [else (bad "csp must be #t or ((directives . (...)) (script-resources . (...)) ...)")]))

  ;; ------------------------------------------------------------ the page
  ;; inline elements' text: (values scripts styles). Tag names in any case,
  ;; attributes parsed (quotes may hold >), comments skipped.
  (define (inline-texts html)
    (let ([n (string-length html)])
      (define (ci-at? i s) (and (<= (+ i (string-length s)) n)
                                (let loop ([k 0]) (or (= k (string-length s))
                                                      (and (char=? (char-downcase (string-ref html (+ i k))) (string-ref s k)) (loop (+ k 1)))))))
      (define (ci-find s from) (let loop ([i from]) (cond [(> (+ i (string-length s)) n) #f] [(ci-at? i s) i] [else (loop (+ i 1))])))
      (define (name-end? i) (or (>= i n) (char-whitespace? (string-ref html i)) (memv (string-ref html i) '(#\> #\/))))
      ;; the attributes from i: (values names index-after->)
      (define (attrs i)
        (let loop ([i i] [names '()])
          (cond
            [(>= i n) (values names n)]
            [(or (char-whitespace? (string-ref html i)) (char=? (string-ref html i) #\/)) (loop (+ i 1) names)]
            [(char=? (string-ref html i) #\>) (values names (+ i 1))]
            [else
             (let* ([e (let ne ([k i]) (if (or (>= k n) (char-whitespace? (string-ref html k)) (memv (string-ref html k) '(#\= #\> #\/))) k (ne (+ k 1))))]
                    [name (string-downcase (substring html i e))]
                    [k (let ws ([k e]) (if (and (< k n) (char-whitespace? (string-ref html k))) (ws (+ k 1)) k))])
               (if (and (< k n) (char=? (string-ref html k) #\=))
                   (let* ([v (let ws ([v (+ k 1)]) (if (and (< v n) (char-whitespace? (string-ref html v))) (ws (+ v 1)) v))]
                          [after (cond [(>= v n) n]
                                       [(memv (string-ref html v) '(#\" #\'))
                                        (let ([q (string-index-from html (string-ref html v) (+ v 1))]) (if q (+ q 1) n))]
                                       [else (let uv ([u v]) (if (or (>= u n) (char-whitespace? (string-ref html u)) (char=? (string-ref html u) #\>)) u (uv (+ u 1))))])])
                     (loop after (cons name names)))
                   (loop e (cons name names))))])))
      (let loop ([i 0] [scripts '()] [styles '()])
        (let ([lt (string-index-from html #\< i)])
          (cond
            [(not lt) (values (reverse scripts) (reverse styles))]
            [(ci-at? lt "<!--") (let ([e (ci-find "-->" (+ lt 4))]) (loop (if e (+ e 3) n) scripts styles))]
            [(exists (lambda (tag) (and (ci-at? (+ lt 1) tag) (name-end? (+ lt 1 (string-length tag))) tag)) '("script" "style"))
             => (lambda (tag)
                  (let-values ([(names start) (attrs (+ lt 1 (string-length tag)))])
                    (let* ([close (or (ci-find (string-append "</" tag) start) n)]
                           [text (substring html start close)])
                      (if (string=? tag "script")
                          (loop close (if (member "src" names) scripts (cons text scripts)) styles)
                          (loop close scripts (cons text styles))))))]
            [else (loop (+ lt 1) scripts styles)])))))

  ;; the islands runtime adds <style>chez-island{display:contents}</style>
  (define runtime-styles '("chez-island{display:contents}"))
  (define (csp-meta setting html extra-script-origins)
    (let*-values ([(scripts styles0) (inline-texts html)]
                  [(styles) (if (string-contains html "<chez-island") (append styles0 runtime-styles) styles0)])
      (define (opt k d) (let ([a (assq k setting)]) (if a (cdr a) d)))
      (define (q h) (if (string-prefix? "'" h) h (string-append "'" h "'")))
      (define (uniq xs) (let loop ([xs xs] [acc '()]) (cond [(null? xs) (reverse acc)] [(member (car xs) acc) (loop (cdr xs) acc)] [else (loop (cdr xs) (cons (car xs) acc))])))
      (let* ([script (uniq (append (opt 'script-resources '("'self'")) extra-script-origins
                                   (map hash-source scripts) (map q (opt 'script-hashes '()))))]
             [style (uniq (append (opt 'style-resources '("'self'")) (map hash-source styles) (map q (opt 'style-hashes '()))))]
             [policy (string-join (append (opt 'directives '())
                                          (list (string-append "script-src " (string-join script " "))
                                                (string-append "style-src " (string-join style " "))))
                                  "; ")])
        (string-append "<meta http-equiv=\"content-security-policy\" content=\""
                       (string-replace-all (string-replace-all policy "&" "&amp;") "\"" "&quot;")
                       "\">")))))
