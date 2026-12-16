#!chezscheme
;; chezstro-7ua
;; Scoped CSS. Every compound selector of every rule gets
;; `:where([data-cs-<id>])` appended (before any pseudo-element), so the rule
;; only matches elements of one component's template, without changing
;; specificity. `:global(sel)` opts a part of a selector out of scoping.
;; Rules inside @media/@supports/@container/@layer blocks are scoped too;
;; @keyframes, @font-face and other at-rules are left as written.
(library (chezstro css)
  (export scope-css scope-id scope-attr-name
          minify-css)   ; chezstro-ui2.3
  (import (chezscheme) (chezstro util))

  ;; Stable short id for a component name (FNV-1a, 32 bit).
  (define (scope-id name)
    (let loop ([bs (bytevector->u8-list (string->utf8 (if (symbol? name) (symbol->string name) name)))]
               [h #x811c9dc5])
      (if (null? bs)
          (string-downcase (number->string h 36))
          (loop (cdr bs) (mod (* (logxor h (car bs)) #x01000193) #x100000000)))))

  (define (scope-attr-name id) (string->symbol (string-append "data-cs-" id)))

  ;; chezstro-ui2.3
  ;; Whitespace and comments out, nothing else changed: strings, url(...)
  ;; and /*! notices */ are kept as written; a run of whitespace becomes
  ;; one space, or none beside { } ; , ! and after a colon; a ; before }
  ;; goes. A space before a colon stays (`a :hover` isn't `a:hover`), and
  ;; so do spaces around + - * / > ~ (calc() needs them). An escape (\: or
  ;; \31 and its space) is text, never structure. A comment isn't a space:
  ;; it goes, unless the words beside it would run together.
  (define (minify-css css)
    (let ([n (string-length css)])
      (let-values ([(out get) (open-string-output-port)])
        (define last #f)      ; the last character written
        (define pending #f)   ; whitespace (or a comment) since then
        (define held-semi #f) ; a ; not yet written: dropped before }
        (define gap #f)       ; a comment, with no whitespace, since last
        (define (word-char? c) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\- #\_ #\\)) (char>? c #\x7f)))
        (define (put c) (put-char out c) (set! last c))
        (define (emit c)
          (when held-semi
            (unless (char=? c #\}) (put #\;))
            (set! held-semi #f))
          (when (and pending last
                     (not (memv last '(#\{ #\} #\; #\, #\: #\!)))
                     (not (memv c '(#\{ #\} #\; #\, #\!))))
            (put #\space))
          (when (and gap (not pending) last (word-char? last) (or (word-char? c) (char=? c #\()))   ; not a function
            (put-string out "/**/"))
          (set! pending #f)
          (set! gap #f)
          (if (char=? c #\;)
              (begin (set! held-semi #t) (set! last #\;))
              (put c)))
        (define (copy i j)
          (unless (= i j)
            (emit (string-ref css i))
            (do ([k (+ i 1) (+ k 1)]) ((= k j)) (put (string-ref css k)))))
        (define (url-at? i)
          (and (<= (+ i 4) n) (string-ci=? (substring css i (+ i 4)) "url(")
               (or (= i 0) (not (or (char-alphabetic? (string-ref css (- i 1))) (char=? (string-ref css (- i 1)) #\-))))
               (let skip ([k (+ i 4)])
                 (cond [(>= k n) #f]
                       [(char-whitespace? (string-ref css k)) (skip (+ k 1))]
                       [else (not (memv (string-ref css k) '(#\" #\')))]))))
        (let loop ([i 0])
          (if (>= i n)
              (begin (when held-semi (put #\;)) (get))
              (let ([c (string-ref css i)])
                (cond
                  [(char-whitespace? c) (set! pending #t) (loop (+ i 1))]
                  [(and (char=? c #\/) (< (+ i 1) n) (char=? (string-ref css (+ i 1)) #\*))
                   (let* ([e (string-contains css "*/" (+ i 2))] [end (if e (+ e 2) n)])
                     (if (and (< (+ i 2) n) (char=? (string-ref css (+ i 2)) #\!))
                         (copy i end)
                         (set! gap #t))
                     (loop end))]
                  ;; an escape: \ and the next character, or up to 6 hex
                  ;; digits and the one whitespace that ends them
                  [(char=? c #\\)
                   (let* ([hex? (lambda (k) (and (< k n) (memv (char-downcase (string-ref css k)) (string->list "0123456789abcdef"))))]
                          [e (if (hex? (+ i 1))
                                 (let h ([k (+ i 1)] [d 0])
                                   (if (and (< d 6) (hex? k)) (h (+ k 1) (+ d 1))
                                       (if (and (< k n) (char-whitespace? (string-ref css k))) (+ k 1) k)))
                                 (min n (+ i 2)))])
                     (copy i e)
                     (set! last #\a)
                     (loop e))]
                  [(memv c '(#\" #\'))
                   (let str ([k (+ i 1)])
                     (cond [(>= k n) (copy i n) (loop n)]
                           [(char=? (string-ref css k) #\\) (str (+ k 2))]
                           [(char=? (string-ref css k) c) (copy i (+ k 1)) (loop (+ k 1))]
                           [else (str (+ k 1))]))]
                  [(url-at? i)
                   (let ([e (let find ([k (+ i 4)])
                              (cond [(>= k n) n]
                                    [(char=? (string-ref css k) #\\) (find (+ k 2))]
                                    [(char=? (string-ref css k) #\)) (+ k 1)]
                                    [else (find (+ k 1))]))])
                     (copy i (min e n))
                     (loop (min e n)))]
                  [else (emit c) (loop (+ i 1))])))))))

  ;; Remove /* comments */ outside of strings.
  (define (strip-comments css)
    (let ([n (string-length css)])
      (let-values ([(out get) (open-string-output-port)])
        (let loop ([i 0] [q #f])
          (cond
            [(>= i n) (get)]
            [q (put-char out (string-ref css i))
               (cond [(and (char=? (string-ref css i) #\\) (< (+ i 1) n))
                      (put-char out (string-ref css (+ i 1))) (loop (+ i 2) q)]
                     [else (loop (+ i 1) (if (char=? (string-ref css i) q) #f q))])]
            [(memv (string-ref css i) '(#\" #\')) (put-char out (string-ref css i)) (loop (+ i 1) (string-ref css i))]
            [(and (char=? (string-ref css i) #\/) (< (+ i 1) n) (char=? (string-ref css (+ i 1)) #\*))
             (let ([e (string-contains css "*/" (+ i 2))]) (loop (if e (+ e 2) n) #f))]
            [else (put-char out (string-ref css i)) (loop (+ i 1) #f)])))))

  ;; Index of the `}` matching the `{` at i (strings respected).
  (define (block-end css i)
    (let ([n (string-length css)])
      (let loop ([j (+ i 1)] [depth 0] [q #f])
        (cond
          [(>= j n) n]
          [q (loop (+ j (if (char=? (string-ref css j) #\\) 2 1)) depth (if (char=? (string-ref css j) q) #f q))]
          [(memv (string-ref css j) '(#\" #\')) (loop (+ j 1) depth (string-ref css j))]
          [(char=? (string-ref css j) #\{) (loop (+ j 1) (+ depth 1) #f)]
          [(char=? (string-ref css j) #\}) (if (= depth 0) j (loop (+ j 1) (- depth 1) #f))]
          [else (loop (+ j 1) depth #f)]))))

  ;; Next index at or after i of one of chars, outside strings; or n.
  (define (scan-to css i chars)
    (let ([n (string-length css)])
      (let loop ([j i] [q #f])
        (cond
          [(>= j n) n]
          [q (loop (+ j (if (char=? (string-ref css j) #\\) 2 1)) (if (char=? (string-ref css j) q) #f q))]
          [(memv (string-ref css j) '(#\" #\')) (loop (+ j 1) (string-ref css j))]
          [(memv (string-ref css j) chars) j]
          [else (loop (+ j 1) #f)]))))

  ;; Split s on ch at nesting depth 0 (parens, brackets, strings).
  (define (split-top s ch)
    (let ([n (string-length s)])
      (let loop ([i 0] [start 0] [depth 0] [q #f] [acc '()])
        (cond
          [(>= i n) (reverse (cons (substring s start n) acc))]
          [q (loop (+ i (if (char=? (string-ref s i) #\\) 2 1)) start depth (if (char=? (string-ref s i) q) #f q) acc)]
          [else
           (let ([c (string-ref s i)])
             (cond
               [(memv c '(#\" #\')) (loop (+ i 1) start depth c acc)]
               [(memv c '(#\( #\[)) (loop (+ i 1) start (+ depth 1) #f acc)]
               [(memv c '(#\) #\])) (loop (+ i 1) start (max 0 (- depth 1)) #f acc)]
               [(and (= depth 0) (char=? c ch)) (loop (+ i 1) (+ i 1) depth #f (cons (substring s start i) acc))]
               [else (loop (+ i 1) start depth #f acc)]))]))))

  ;; Tokenize a selector into compounds and combinators: list of
  ;; (compound . "x") and (comb . " > ").
  (define (selector-parts sel)
    (let ([n (string-length sel)])
      (let loop ([i 0] [start 0] [depth 0] [acc '()])
        (define (push-compound acc)
          (if (> i start) (cons (cons 'compound (substring sel start i)) acc) acc))
        (cond
          [(>= i n) (reverse (push-compound acc))]
          [else
           (let ([c (string-ref sel i)])
             (cond
               [(memv c '(#\( #\[)) (loop (+ i 1) start (+ depth 1) acc)]
               [(memv c '(#\) #\])) (loop (+ i 1) start (max 0 (- depth 1)) acc)]
               [(and (= depth 0) (or (char-whitespace? c) (memv c '(#\> #\+ #\~))))
                ;; consume the whole combinator run
                (let cl ([j i] [sym #f])
                  (if (and (< j n) (or (char-whitespace? (string-ref sel j)) (memv (string-ref sel j) '(#\> #\+ #\~))))
                      (cl (+ j 1) (or sym (and (memv (string-ref sel j) '(#\> #\+ #\~)) (string-ref sel j))))
                      (loop j j 0 (cons (cons 'comb (if sym (string #\space sym #\space) " ")) (push-compound acc)))))]
               [else (loop (+ i 1) start depth acc)]))]))))

  (define legacy-pseudo-elements '(":before" ":after" ":first-line" ":first-letter"))

  ;; Replace every :global(x) in s by x. -> (values string had-global?)
  (define (unwrap-global s)
    (let loop ([s s] [found? #f])
      (let ([i (string-contains s ":global(")])
        (if (not i)
            (values s found?)
            (let* ([open (+ i 7)]
                   [close (let scan ([j (+ open 1)] [depth 0])
                            (cond [(>= j (string-length s)) #f]
                                  [(char=? (string-ref s j) #\() (scan (+ j 1) (+ depth 1))]
                                  [(char=? (string-ref s j) #\)) (if (= depth 0) j (scan (+ j 1) (- depth 1)))]
                                  [else (scan (+ j 1) depth)]))])
              (if close
                  (loop (string-append (substring s 0 i) (substring s (+ open 1) close) (substring s (+ close 1) (string-length s))) #t)
                  (values s found?)))))))

  (define (scope-compound compound tag)
    (cond
      ;; a compound that mentions :global(...) is left unscoped
      [(string-contains compound ":global(")
       (let-values ([(s _) (unwrap-global compound)]) s)]
      [else
       (let ([pe (or (string-contains compound "::")
                     (let loop ([ps legacy-pseudo-elements])
                       (cond [(null? ps) #f]
                             [(let ([k (string-contains compound (car ps))])
                                (and k (not (and (> k 0) (char=? (string-ref compound (- k 1)) #\:))) k))
                              => (lambda (k) k)]
                             [else (loop (cdr ps))])))])
         (if pe
             (string-append (substring compound 0 pe) tag (substring compound pe (string-length compound)))
             (string-append compound tag)))]))

  (define (scope-selector sel tag)
    (let ([sel (string-trim sel)])
      (if (and (string-prefix? ":global(" sel) (string-suffix? ")" sel)
               (= (length (selector-parts sel)) 1))
          (substring sel 8 (- (string-length sel) 1))
          (apply string-append
                 (map (lambda (p) (if (eq? (car p) 'comb) (cdr p) (scope-compound (cdr p) tag)))
                      (selector-parts sel))))))

  (define (scope-selector-list prelude tag)
    (string-join (map (lambda (s) (scope-selector s tag)) (split-top prelude #\,)) ", "))

  (define scoping-at-rules '("@media" "@supports" "@container" "@layer" "@scope" "@document" "@starting-style"))

  ;; "@media(max-width:1px)" -> "@media"
  (define (at-rule-name prelude)
    (let ([n (string-length prelude)])
      (let loop ([j 1])
        (if (and (< j n) (let ([c (string-ref prelude j)]) (or (char-alphabetic? c) (char-numeric? c) (char=? c #\-))))
            (loop (+ j 1))
            (string-downcase (substring prelude 0 j))))))

  (define (scope-rules css tag)
    (let ([n (string-length css)])
      (let loop ([i 0] [acc '()])
        (let ([i (let skip ([i i]) (if (and (< i n) (char-whitespace? (string-ref css i))) (skip (+ i 1)) i))])
          (cond
            [(>= i n) (string-join (reverse acc) "\n")]
            [(char=? (string-ref css i) #\@)
             (let ([stop (scan-to css i '(#\{ #\;))])
               (if (or (>= stop n) (char=? (string-ref css stop) #\;))
                   (loop (min n (+ stop 1)) (cons (substring css i (min n (+ stop 1))) acc))
                   (let* ([end (block-end css stop)]
                          [prelude (string-trim (substring css i stop))]
                          [name (at-rule-name prelude)]
                          [body (substring css (+ stop 1) end)])
                     (loop (min n (+ end 1))
                           (cons (if (member name scoping-at-rules)
                                     (string-append prelude " {\n" (scope-rules body tag) "\n}")
                                     (string-append prelude " {" body "}"))
                                 acc)))))]
            [else
             (let ([stop (scan-to css i '(#\{))])
               (if (>= stop n)
                   (string-join (reverse acc) "\n")   ; trailing garbage dropped
                   (let ([end (block-end css stop)])
                     (loop (min n (+ end 1))
                           (cons (string-append (scope-selector-list (substring css i stop) tag)
                                                " {" (substring css (+ stop 1) end) "}")
                                 acc)))))])))))

  (define cache (make-hashtable string-hash string=?))
  (define cache-lock (make-mutex))   ; chezstro-pfu.7.1

  ;; Scope css to elements carrying the attribute data-cs-<id>.
  (define (scope-css css id)
    (let ([key (string-append id "\x0;" css)])
      (or (with-mutex cache-lock (hashtable-ref cache key #f))
          (let ([out (scope-rules (strip-comments css)
                                  (string-append ":where([" (symbol->string (scope-attr-name id)) "])"))])
            (with-mutex cache-lock (hashtable-set! cache key out))
            out))))
  )
