#!chezscheme
;; chezstro-jvb
;; Frontmatter: a `---` fenced block of a YAML subset at the top of a file.
;;
;; Supported: `key: scalar`, quoted strings, true/false/null, integers and
;; decimals, inline lists `[a, b]`, block lists (`- item`), nested maps by
;; indentation, and `#` comment lines. Keys become symbols.
(library (chezstro frontmatter)
  (export split-frontmatter parse-yaml parse-scalar)
  (import (chezscheme) (chezstro util))

  ;; Returns (values data-alist body-string).
  (define (split-frontmatter text)
    (let ([text (if (string-prefix? "\xFEFF;" text) (substring text 1 (string-length text)) text)])
      (if (or (string-prefix? "---\n" text) (string-prefix? "---\r\n" text))
          (let* ([start (+ 1 (string-index text #\newline))]
                 [end (find-fence text start)])
            (if end
                (let* ([after (string-index-from text #\newline end)]
                       [body (if after (substring text (+ after 1) (string-length text)) "")])
                  (values (parse-yaml (substring text start end)) body))
                (values '() text)))
          (values '() text))))

  ;; Position of a line that is exactly "---" at or after start.
  (define (find-fence text start)
    (let loop ([pos start])
      (cond
        [(>= pos (string-length text)) #f]
        [else
         (let* ([nl (string-index-from text #\newline pos)]
                [line (string-trim-right (substring text pos (or nl (string-length text))))])
           (cond [(string=? line "---") pos]
                 [nl (loop (+ nl 1))]
                 [else #f]))])))

  (define (indent-of line)
    (let loop ([i 0])
      (if (and (< i (string-length line)) (char=? (string-ref line i) #\space)) (loop (+ i 1)) i)))

  (define (meaningful? line)
    (let ([t (string-trim line)])
      (not (or (string=? t "") (string-prefix? "#" t)))))

  (define (parse-yaml text)
    (let ([lines (filter meaningful? (map (lambda (l) (string-trim-right l)) (string-split text #\newline)))])
      (let-values ([(v rest) (parse-block lines (if (null? lines) 0 (indent-of (car lines))))])
        (if (list? v) v '()))))

  ;; Parse lines at exactly `indent`; returns (values value remaining-lines).
  (define (parse-block lines indent)
    (if (and (pair? lines) (string-prefix? "- " (string-trim-left (car lines))))
        (parse-list lines indent)
        (parse-map lines indent)))

  (define (parse-list lines indent)
    (let loop ([lines lines] [acc '()])
      (if (and (pair? lines)
               (= (indent-of (car lines)) indent)
               (string-prefix? "-" (string-trim-left (car lines))))
          (let ([item (string-trim (substring (string-trim-left (car lines)) 1 (string-length (string-trim-left (car lines)))))])
            (if (and (string-index item #\:) (not (quoted? item)) (key-line? item))
                ;; "- key: v" starts a map item
                (let-values ([(m rest) (parse-map (cons (string-append (make-string (+ indent 2) #\space) item) (cdr lines)) (+ indent 2))])
                  (loop rest (cons m acc)))
                (loop (cdr lines) (cons (parse-scalar item) acc))))
          (values (reverse acc) lines))))

  (define (quoted? s) (and (> (string-length s) 0) (memv (string-ref s 0) '(#\" #\'))))

  (define (key-line? s)
    (let ([i (string-index s #\:)])
      (and i (> i 0)
           (or (= (+ i 1) (string-length s)) (char=? (string-ref s (+ i 1)) #\space))
           (not (string-index (substring s 0 i) #\space)))))

  (define (parse-map lines indent)
    (let loop ([lines lines] [acc '()])
      (if (and (pair? lines) (= (indent-of (car lines)) indent) (key-line? (string-trim (car lines))))
          (let* ([line (string-trim (car lines))]
                 [i (string-index line #\:)]
                 [key (string->symbol (substring line 0 i))]
                 [rest-str (string-trim (substring line (+ i 1) (string-length line)))])
            (if (string=? rest-str "")
                (if (and (pair? (cdr lines)) (> (indent-of (cadr lines)) indent))
                    (let-values ([(v rest) (parse-block (cdr lines) (indent-of (cadr lines)))])
                      (loop rest (cons (cons key v) acc)))
                    ;; "key:" with an indented-at-same-level list is common YAML too
                    (if (and (pair? (cdr lines)) (= (indent-of (cadr lines)) indent)
                             (string-prefix? "- " (string-trim-left (cadr lines))))
                        (let-values ([(v rest) (parse-list (cdr lines) indent)])
                          (loop rest (cons (cons key v) acc)))
                        (loop (cdr lines) (cons (cons key 'null) acc))))
                (loop (cdr lines) (cons (cons key (parse-scalar rest-str)) acc))))
          (values (reverse acc) lines))))

  (define (strip-comment s)
    ;; " # comment" after an unquoted scalar
    (let ([i (string-contains s " #")])
      (if (and i (not (quoted? s))) (string-trim-right (substring s 0 i)) s)))

  ;; If s starts with a quoted string followed only by spaces and an optional
  ;; `# comment`, return just the quoted part.
  (define (strip-after-quote s)
    (let ([n (string-length s)])
      (if (not (quoted? s))
          s
          (let ([q (string-ref s 0)])
            (let loop ([i 1])
              (cond
                [(>= i n) s]
                [(and (char=? q #\") (char=? (string-ref s i) #\\)) (loop (+ i 2))]
                [(char=? (string-ref s i) q)
                 (if (and (char=? q #\') (< (+ i 1) n) (char=? (string-ref s (+ i 1)) #\'))
                     (loop (+ i 2))
                     (let ([rest (string-trim (substring s (+ i 1) n))])
                       (if (or (string=? rest "") (string-prefix? "#" rest)) (substring s 0 (+ i 1)) s)))]
                [else (loop (+ i 1))]))))))

  (define (parse-scalar raw)
    (let ([s (strip-comment (strip-after-quote (string-trim raw)))])
      (cond
        [(string=? s "") ""]
        [(and (>= (string-length s) 2) (char=? (string-ref s 0) #\")
              (char=? (string-ref s (- (string-length s) 1)) #\"))
         (unescape-double (substring s 1 (- (string-length s) 1)))]
        [(and (>= (string-length s) 2) (char=? (string-ref s 0) #\')
              (char=? (string-ref s (- (string-length s) 1)) #\'))
         (string-replace-all (substring s 1 (- (string-length s) 1)) "''" "'")]
        [(and (string-prefix? "[" s) (string-suffix? "]" s))
         (let ([inner (string-trim (substring s 1 (- (string-length s) 1)))])
           (if (string=? inner "")
               '()
               (map parse-scalar (split-inline-list inner))))]
        [(member s '("true" "True" "yes")) #t]
        [(member s '("false" "False" "no")) #f]
        [(member s '("null" "~")) 'null]
        [(numeric-literal? s) (string->number s)]
        [else s])))

  (define (numeric-literal? s)
    (and (string->number s)
         (for-all (lambda (c) (or (char-numeric? c) (memv c '(#\- #\. #\+)))) (string->list s))))

  ;; Split "a, 'b, c', d" on commas outside quotes.
  (define (split-inline-list s)
    (let loop ([cs (string->list s)] [cur '()] [q #f] [acc '()])
      (cond
        [(null? cs) (reverse (cons (list->string (reverse cur)) acc))]
        [(and q (char=? (car cs) q)) (loop (cdr cs) (cons (car cs) cur) #f acc)]
        [q (loop (cdr cs) (cons (car cs) cur) q acc)]
        [(memv (car cs) '(#\" #\')) (loop (cdr cs) (cons (car cs) cur) (car cs) acc)]
        [(char=? (car cs) #\,) (loop (cdr cs) '() #f (cons (list->string (reverse cur)) acc))]
        [else (loop (cdr cs) (cons (car cs) cur) q acc)])))

  (define (unescape-double s)
    (let loop ([cs (string->list s)] [acc '()])
      (cond
        [(null? cs) (list->string (reverse acc))]
        [(and (char=? (car cs) #\\) (pair? (cdr cs)))
         (loop (cddr cs)
               (cons (case (cadr cs) [(#\n) #\newline] [(#\t) #\tab] [else (cadr cs)]) acc))]
        [else (loop (cdr cs) (cons (car cs) acc))])))
  )
