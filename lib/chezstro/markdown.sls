#!chezscheme
;; chezstro-jvb
;; Markdown -> SXML. A pragmatic CommonMark subset plus GFM tables and
;; strikethrough: ATX headings (with slug ids), paragraphs, emphasis, code
;; spans, fenced and indented code, links, images, autolinks, block quotes,
;; nested ordered/unordered lists, thematic breaks, HTML blocks and inline
;; HTML (passed through raw), hard line breaks and entities.
(library (chezstro markdown)
  (export markdown->sxml markdown-headings sxml-text
          mdx-enabled? markdown-evaluator markdown-frontmatter
          markdown-transforms  ; chezstro-x8u
          markdoc-enabled? markdoc-tags markdoc-variables  ; chezstro-2tg.6
          markdoc-file markdoc-root)  ; chezstro-ui2.13
  (import (chezscheme) (chezstro util) (chezstro html) (chezstro highlight))

  ;; ============================================================ helpers

  (define (expand-tabs line)
    (if (string-index line #\tab) (string-replace-all line "\t" "    ") line))

  (define (blank? line) (string-blank? line))

  (define (leading-spaces line)
    (let loop ([i 0])
      (if (and (< i (string-length line)) (char=? (string-ref line i) #\space)) (loop (+ i 1)) i)))

  (define (drop-spaces line k)
    ;; Remove up to k leading spaces.
    (let ([n (min k (leading-spaces line))]) (substring line n (string-length line))))

  (define (char-run s i c)
    (let loop ([j i])
      (if (and (< j (string-length s)) (char=? (string-ref s j) c)) (loop (+ j 1)) (- j i))))

  ;; Plain text of an SXML tree (for heading ids and image alt text).
  (define (sxml-text node)
    (cond
      [(string? node) node]
      [(and (pair? node) (memq (car node) '(*raw* *comment*))) ""]
      [(and (pair? node) (symbol? (car node)))
       (apply string-append (map sxml-text (sxml-children node)))]
      [(pair? node) (apply string-append (map sxml-text node))]
      [else ""]))

  (define heading-ids (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread

  ;; chezstro-cda
  ;; Link reference definitions: normalized label -> (href . title)
  (define link-refs (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread

  (define (normalize-label s)
    (string-join (filter (lambda (w) (not (string=? w ""))) (string-split (string-downcase (string-trim s)) #\space)) " "))

  ;; `[label]: dest "title"` -> (label href title) or #f
  (define (link-definition line)
    (let ([t (string-trim line)])
      (and (< (leading-spaces line) 4)
           (string-prefix? "[" t)
           (let ([close (string-contains t "]:")])
             (and close (> close 1)
                  (not (string-index (substring t 1 close) #\]))
                  (not (char=? (string-ref t 1) #\^))   ; chezstro-xm6: footnotes are not links
                  (let* ([label (substring t 1 close)]
                         [rest (string-trim (substring t (+ close 2) (string-length t)))])
                    ;; chezstro-xm6: the destination (and optional title) must be
                    ;; the whole rest of the line
                    (and (not (string=? rest ""))
                         (let* ([wrapped (string-append "(" rest ")")]
                                [n (string-length wrapped)])
                           (let-values ([(href title end) (parse-link-dest wrapped 0)])
                             (and href (= end n)
                                  ;; anything after the destination must be a quoted title
                                  (let* ([after (if (string-prefix? "<" rest)
                                                    (let ([gt (string-index rest #\>)]) (if gt (substring rest (+ gt 1) (string-length rest)) ""))
                                                    (let ([sp (let f ([j 0]) (cond [(>= j (string-length rest)) #f]
                                                                                   [(char-whitespace? (string-ref rest j)) j]
                                                                                   [else (f (+ j 1))]))])
                                                      (if sp (substring rest sp (string-length rest)) "")))]
                                         [after (string-trim after)])
                                    (or (string=? after "")
                                        (and title (>= (string-length after) 2)
                                             (let ([o (string-ref after 0)] [c (string-ref after (- (string-length after) 1))])
                                               (or (and (char=? o #\") (char=? c #\"))
                                                   (and (char=? o #\') (char=? c #\'))
                                                   (and (char=? o #\() (char=? c #\))))))))
                                  (list (normalize-label label) (unescape-link href) title)))))))))))

  ;; Remove definitions (outside fenced code) and record them.
  ;; chezstro-xm6: a definition cannot interrupt a paragraph: it must follow
  ;; a blank line, the start, another definition, or a heading/rule line.
  (define (collect-link-definitions lines)
    (let loop ([ls lines] [fence #f] [acc '()] [may-start? #t])
      (cond
        [(null? ls) (reverse acc)]
        [fence (let ([closed? (fence-end? (car ls) (car fence) (cdr fence))])
                 (loop (cdr ls) (if closed? #f fence) (cons (car ls) acc) closed?))]   ; chezstro-hxn
        [(fence-start (car ls)) => (lambda (f) (loop (cdr ls) (cons (cadr f) (caddr f)) (cons (car ls) acc) #f))]
        [(and may-start? (link-definition (car ls)))
         => (lambda (d)
              (unless (hashtable-ref (link-refs) (car d) #f)   ; first definition wins
                (hashtable-set! (link-refs) (car d) (cons (cadr d) (caddr d))))
              (loop (cdr ls) #f acc #t))]
        [else
         (let ([l (car ls)])
           (loop (cdr ls) #f (cons l acc)
                 (or (blank? l) (and (atx-heading l) #t) (and (setext-underline l) #t))))])))

  (define (setext-underline line)
    (let ([t (string-trim line)])
      (and (< (leading-spaces line) 4) (> (string-length t) 0)
           (let ([c (string-ref t 0)])
             (and (memv c '(#\= #\-)) (for-all (lambda (x) (char=? x c)) (string->list t))
                  (if (char=? c #\=) 1 2))))))

  ;; base, base-1, base-2, ... skipping any id already used in the document.
  (define (unique-id base)
    (let* ([table (heading-ids)]
           [base (if (string=? base "") "section" base)])
      (let loop ([n 0])
        (let ([id (if (= n 0) base (string-append base "-" (number->string n)))])
          (if (hashtable-ref table id #f)
              (loop (+ n 1))
              (begin (hashtable-set! table id #t) id))))))

  ;; ============================================================ MDX-lite
  ;; chezstro-kzs
  ;; In .mdx documents (mdx-enabled? #t):
  ;;   {(Card (@ (title "x")) "child")}  literal SXML (components expand later)
  ;;   {,(format-date (alist-ref frontmatter 'date))}  evaluated expression
  ;;   :::(Callout (@ (type "tip")))     container: the markdown up to the
  ;;   ...markdown...                     matching ::: becomes the element's
  ;;   :::                                children
  ;; Both brace forms work inline and as a block (a line starting with `{`).

  (define mdx-enabled? (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread
  ;; datum -> value; set by the builder to evaluate in the project environment
  (define markdown-evaluator (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread
  ;; frontmatter alist visible to expressions as `frontmatter`
  (define markdown-frontmatter (make-thread-parameter '()))   ; chezstro-pfu.7.1: per thread

  (define (mdx-fail fmt . args)
    (raise (condition (make-error) (make-who-condition 'mdx) (make-message-condition (apply format fmt args)))))

  ;; s[i] is `{`. -> (values datum end) with end just past the closing `}`,
  ;; or (values #f #f). Nothing is evaluated here.
  (define (read-mdx-expr s i)
    (let ([n (string-length s)])
      (if (not (and (< (+ i 1) n) (memv (string-ref s (+ i 1)) '(#\( #\,))))
          (values #f #f)
          (let* ([p (open-string-input-port (substring s (+ i 1) n))]
                 [datum (guard (c [#t (eof-object)]) (read p))])
            (if (eof-object? datum)
                (values #f #f)
                (let* ([after (+ i 1 (port-position p))]
                       [close (let skip ([j after]) (cond [(>= j n) #f]
                                                          [(char-whitespace? (string-ref s j)) (skip (+ j 1))]
                                                          [(char=? (string-ref s j) #\}) j]
                                                          [else #f]))])
                  (if close
                      (values datum (+ close 1))
                      (values #f #f))))))))

  ;; A block expression: lines whose (trimmed) text is exactly one {expr},
  ;; possibly spanning lines. -> (values datum remaining-lines) or (values #f #f).
  (define (mdx-block-expr lines)
    (if (not (and (mdx-enabled?) (pair? lines) (< (leading-spaces (car lines)) 4)
                  (let ([t (string-trim-left (car lines))]) (or (string-prefix? "{(" t) (string-prefix? "{," t)))))
        (values #f #f)
        (let grow ([ls (cdr lines)] [text (string-trim-left (car lines))])
          (let-values ([(datum end) (read-mdx-expr text 0)])
            (cond
              [datum (if (string-blank? (substring text end (string-length text))) (values datum ls) (values #f #f))]
              [(and (pair? ls) (not (blank? (car ls))) (< (string-length text) 100000))
               (grow (cdr ls) (string-append text "\n" (car ls)))]
              [else (values #f #f)])))))

  (define (mdx-value datum)
    (if (and (pair? datum) (eq? (car datum) 'unquote) (pair? (cdr datum)))
        (let ([ev (markdown-evaluator)])
          (unless ev (mdx-fail "expressions {,...} need a project environment (render inside a build)"))
          (let ([v (ev (cadr datum) (markdown-frontmatter))])
            (cond [(or (string? v) (pair? v) (null? v)) v]
                  [(or (number? v) (symbol? v) (char? v)) (format "~a" v)]
                  [(or (not v) (eq? v (void))) '()]
                  [else (format "~a" v)])))
        datum))

  (define (container-start? line)
    (and (mdx-enabled?) (< (leading-spaces line) 4) (string-prefix? ":::(" (string-trim-left line))))

  ;; Interrupts a paragraph: a container opener, or a line that is exactly one {expr}.
  (define (mdx-block-start? line)
    (or (container-start? line)
        (let-values ([(d rest) (mdx-block-expr (list line))]) (and d #t))))

  (define (container-close? line) (string=? (string-trim line) ":::"))

  ;; ============================================================ Markdoc
  ;; chezstro-2tg.6
  ;; In .mdoc documents (markdoc-enabled? #t):
  ;;   {% callout type="tip" %} ... {% /callout %}   a tag around markdown
  ;;   {% youtube id="x" /%}                          a tag without content
  ;;   {% $frontmatter.title %}  {% $version %}       variables
  ;;   {% if $x %} ... {% else /%} ... {% /if %}      conditionals
  ;;   # Heading {% #custom-id .big %}                 annotations
  ;; Tags render as the components (markdoc (tags ...)) maps them to; a tag
  ;; written with a capital (Card) is that component.

  (define markdoc-enabled? (make-thread-parameter #f))
  ;; ((callout . Callout) ...)
  (define markdoc-tags (make-thread-parameter '()))
  ;; ((version . "1.2") ...): $version
  (define markdoc-variables (make-thread-parameter '()))
  ;; chezstro-ui2.13: the document being read, which partials are relative to,
  ;; and the partials being read (a partial can't include itself)
  (define markdoc-file (make-thread-parameter #f))
  (define markdoc-root (make-thread-parameter #f))   ; where /x partials start
  (define markdoc-partials (make-thread-parameter '()))

  (define (markdoc-fail fmt . args)
    (raise (condition (make-error) (make-who-condition 'markdoc) (make-message-condition (apply format fmt args)))))

  ;; A parsed {% ... %}: kind is open, self (closes itself), close, var, annotation.
  (define-record-type mdoc-tag (fields kind name attrs value))

  ;; s[i..] starts with "{%". -> (values tag end) with end past "%}", or (values #f #f)
  (define (read-mdoc-tag s i)
    (let ([n (string-length s)])
      (define (ws j) (if (and (< j n) (char-whitespace? (string-ref s j))) (ws (+ j 1)) j))
      (define (name-char? c) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\- #\_))))
      (define (read-name j) (let loop ([k j]) (if (and (< k n) (name-char? (string-ref s k))) (loop (+ k 1)) (values (substring s j k) k))))
      ;; -> (values value-expression end)
      (define (read-value j)
        (let ([j (ws j)])
          (when (>= j n) (markdoc-fail "unfinished tag: ~a" (substring s i n)))
          (let ([c (string-ref s j)])
            (cond
              [(char=? c #\")
               (let loop ([k (+ j 1)] [acc '()])
                 (cond [(>= k n) (markdoc-fail "unclosed string in ~a" (substring s i n))]
                       [(char=? (string-ref s k) #\") (values (list->string (reverse acc)) (+ k 1))]
                       [(and (char=? (string-ref s k) #\\) (< (+ k 1) n))
                        (let ([e (string-ref s (+ k 1))])
                          (loop (+ k 2) (cons (case e [(#\n) #\newline] [(#\t) #\tab] [else e]) acc)))]
                       [else (loop (+ k 1) (cons (string-ref s k) acc))]))]
              [(char=? c #\$)
               (let loop ([k (+ j 1)] [path '()])
                 (let-values ([(nm e) (read-name k)])
                   (when (string=? nm "") (markdoc-fail "bad variable in ~a" (substring s i n)))
                   (let ([path (cons (string->symbol nm) path)])
                     (if (and (< e n) (char=? (string-ref s e) #\.))
                         (loop (+ e 1) path)
                         (values (cons '$ (reverse path)) e)))))]
              ;; chezstro-ui2.13: {name: "x", "other-key": 2}
              [(char=? c #\{)
               (let loop ([k (+ j 1)] [items '()])
                 (let ([k (ws k)])
                   (cond
                     [(>= k n) (markdoc-fail "unclosed {...} in ~a" (substring s i n))]
                     [(char=? (string-ref s k) #\}) (values (cons 'hash (reverse items)) (+ k 1))]
                     [else
                      (let-values ([(key e) (if (char=? (string-ref s k) #\")
                                                (let-values ([(v e) (read-value k)]) (values v e))
                                                (read-name k))])
                        (let ([e (ws e)])
                          (unless (and (not (string=? key "")) (< e n) (char=? (string-ref s e) #\:))
                            (markdoc-fail "write {name: value} in ~a" (substring s i (min n (+ e 20)))))
                          (let-values ([(v e2) (read-value (+ e 1))])
                            (let ([e2 (ws e2)])
                              (loop (if (and (< e2 n) (char=? (string-ref s e2) #\,)) (+ e2 1) e2)
                                    (cons (cons (string->symbol key) v) items))))))])))]
              [(char=? c #\[)
               (let loop ([k (+ j 1)] [items '()])
                 (let ([k (ws k)])
                   (cond [(and (< k n) (char=? (string-ref s k) #\])) (values (cons 'array (reverse items)) (+ k 1))]
                         [else (let-values ([(v e) (read-value k)])
                                 (let ([e (ws e)])
                                   (loop (if (and (< e n) (char=? (string-ref s e) #\,)) (+ e 1) e) (cons v items))))])))]
              [(or (char-numeric? c) (char=? c #\-))
               (let loop ([k (+ j 1)])
                 (if (and (< k n) (or (char-numeric? (string-ref s k)) (char=? (string-ref s k) #\.)))
                     (loop (+ k 1))
                     (let ([num (string->number (substring s j k))])
                       (unless num (markdoc-fail "bad number in ~a" (substring s i n)))
                       (values num k))))]
              [(char-alphabetic? c)
               (let-values ([(nm e) (read-name j)])
                 (cond
                   [(string=? nm "true") (values #t e)]
                   [(string=? nm "false") (values #f e)]
                   [(string=? nm "null") (values 'null e)]
                   [(and (< e n) (char=? (string-ref s e) #\())
                    (let loop ([k (+ e 1)] [args '()])
                      (let ([k (ws k)])
                        (cond [(and (< k n) (char=? (string-ref s k) #\))) (values (cons* 'call (string->symbol nm) (reverse args)) (+ k 1))]
                              [else (let-values ([(v e2) (read-value k)])
                                      (let ([e2 (ws e2)])
                                        (loop (if (and (< e2 n) (char=? (string-ref s e2) #\,)) (+ e2 1) e2) (cons v args))))])))]
                   [else (markdoc-fail "~a: write strings in quotes (in ~a)" nm (substring s i n))]))]
              [else (markdoc-fail "unexpected ~a in ~a" c (substring s i n))]))))
      (define (closing j) (let ([j (ws j)]) (and (< (+ j 1) n) (char=? (string-ref s j) #\%) (char=? (string-ref s (+ j 1)) #\}) (+ j 2))))
      (if (not (and (< (+ i 1) n) (char=? (string-ref s i) #\{) (char=? (string-ref s (+ i 1)) #\%)))
          (values #f #f)
          (let ([j (ws (+ i 2))])
            (cond
              [(>= j n) (values #f #f)]
              ;; {% /name %}
              [(char=? (string-ref s j) #\/)
               (let-values ([(nm e) (read-name (+ j 1))])
                 (let ([end (closing e)])
                   (if (and end (not (string=? nm "")))
                       (values (make-mdoc-tag 'close (string->symbol nm) '() #f) end)
                       (markdoc-fail "bad closing tag: ~a" (substring s i (min n (+ j 40)))))))]
              ;; {% $var %}
              [(char=? (string-ref s j) #\$)
               (let-values ([(v e) (read-value j)])
                 (let ([end (closing e)])
                   (unless end (markdoc-fail "a variable tag holds just the variable: ~a" (substring s i (min n (+ e 20)))))
                   (values (make-mdoc-tag 'var #f '() v) end)))]
              [else
               ;; name (or annotation) then attributes
               (let-values ([(nm e) (if (memv (string-ref s j) '(#\. #\#))
                                        (values "" j)
                                        (let-values ([(nm e) (read-name j)])
                                          ;; {% width="25%" %}: an annotation's attribute
                                          (let ([e2 (ws e)]) (if (and (< e2 n) (char=? (string-ref s e2) #\=)) (values "" j) (values nm e)))))])
                 (let loop ([k e] [attrs '()] [primary #f])
                   (let ([k (ws k)])
                     (cond
                       [(>= k n) (markdoc-fail "tag never closed with %}: ~a" (substring s i (min n (+ i 60))))]
                       [(closing k)
                        => (lambda (end)
                             (values (make-mdoc-tag (if (string=? nm "") 'annotation 'open) (and (not (string=? nm "")) (string->symbol nm)) (reverse attrs) primary) end))]
                       [(and (char=? (string-ref s k) #\/) (closing (+ k 1)))
                        => (lambda (end)
                             (when (string=? nm "") (markdoc-fail "an annotation can't close itself: ~a" (substring s i end)))
                             (values (make-mdoc-tag 'self (string->symbol nm) (reverse attrs) primary) end))]
                       [(memv (string-ref s k) '(#\. #\#))
                        (let-values ([(v e2) (read-name (+ k 1))])
                          (when (string=? v "") (markdoc-fail "empty class or id in ~a" (substring s i (min n (+ k 20)))))
                          (loop e2 (cons (cons (if (char=? (string-ref s k) #\.) 'class 'id) v) attrs) primary))]
                       [(char-alphabetic? (string-ref s k))
                        (let-values ([(key e2) (read-name k)])
                          (let ([e3 (ws e2)])
                            (if (and (< e3 n) (char=? (string-ref s e3) #\=))
                                (let-values ([(v e4) (read-value (+ e3 1))])
                                  (loop e4 (cons (cons (string->symbol key) v) attrs) primary))
                                ;; a bare value: the primary one (if's condition)
                                (let-values ([(v e4) (read-value k)])
                                  (when primary (markdoc-fail "only one value without a name: ~a" (substring s i e4)))
                                  (loop e4 attrs (list v))))))]
                       [else
                        (let-values ([(v e2) (read-value k)])
                          (when primary (markdoc-fail "only one value without a name: ~a" (substring s i e2)))
                          (loop e2 attrs (list v)))]))))])))))

  ;; value expression -> Scheme value
  (define (markdoc-eval v)
    (cond
      [(and (pair? v) (eq? (car v) '$))
       (let* ([path (cdr v)]
              [start (if (eq? (car path) 'frontmatter)
                         (markdown-frontmatter)
                         (let ([p (assq (car path) (markdoc-variables))]) (if p (cdr p) 'null)))])
         (let walk ([x start] [rest (cdr path)])
           (cond [(null? rest) x]
                 [(and (list? x) (andmap pair? x) (assq (car rest) x)) => (lambda (p) (walk (cdr p) (cdr rest)))]
                 [else 'null])))]
      [(and (pair? v) (eq? (car v) 'array)) (map markdoc-eval (cdr v))]
      [(and (pair? v) (eq? (car v) 'hash)) (map (lambda (p) (cons (car p) (markdoc-eval (cdr p)))) (cdr v))]   ; chezstro-ui2.13
      [(and (pair? v) (eq? (car v) 'call))
       (let ([args (map markdoc-eval (cddr v))])
         (case (cadr v)
           [(equals) (and (pair? args) (andmap (lambda (a) (equal? a (car args))) (cdr args)))]
           [(not) (not (markdoc-true? (if (pair? args) (car args) 'null)))]
           [(and) (andmap markdoc-true? args)]
           [(or) (and (exists markdoc-true? args) #t)]
           ;; the fallback only for an undefined value, as in Markdoc
           [(default) (cond [(null? args) 'null] [(and (eq? (car args) 'null) (pair? (cdr args))) (cadr args)] [else (car args)])]
           [else (markdoc-fail "unknown function ~a (there are equals, not, and, or, default)" (cadr v))]))]
      [else v]))

  ;; Markdoc: only false, null and undefined are falsey (0 and "" are not)
  (define (markdoc-true? v) (not (or (not v) (eq? v 'null))))

  ;; value -> SXML nodes
  (define (markdoc-nodes v)
    (cond [(or (eq? v 'null) (not v) (null? v)) '()]
          [(string? v) (list v)]
          [(eq? v #t) (list "true")]
          [else (list (format "~a" v))]))

  (define (markdoc-element tag children)
    (let* ([name (mdoc-tag-name tag)]
           [mapped (assq name (markdoc-tags))]
           [sym (cond [mapped (cdr mapped)]
                      [(char-upper-case? (string-ref (symbol->string name) 0)) name]
                      [else (markdoc-fail "unknown tag {% ~a %}: map it to a component in (markdoc (tags (~a . Component)))" name name)])]
           [attrs (markdoc-attrs (mdoc-tag-attrs tag))])
      (when (mdoc-tag-value tag) (markdoc-fail "{% ~a %} has a value without a name; write key=value" name))
      `(,sym ,@(if (null? attrs) '() `((@ ,@attrs))) ,@children)))

  ;; ((k . expr) ...) -> SXML attributes; classes join, null drops
  (define (markdoc-attrs attrs)
    (let* ([classes (map cdr (filter (lambda (a) (eq? (car a) 'class)) attrs))]
           [others (filter (lambda (a) (not (eq? (car a) 'class))) attrs)])
      (append
        (if (null? classes) '() `((class ,(string-join classes " "))))
        (fold-right (lambda (a acc)
                      (let ([v (markdoc-eval (cdr a))])
                        (cond [(eq? v 'null) acc]
                              [(eq? v #t) (cons (list (car a) "true") acc)]
                              [(not v) (cons (list (car a) "false") acc)]
                              [(number? v) (cons (list (car a) (number->string v)) acc)]
                              [else (cons (list (car a) v) acc)])))
                    '() others))))

  ;; A line that is exactly one tag. -> mdoc-tag or #f
  (define (markdoc-line-tag line)
    (and (markdoc-enabled?) (< (leading-spaces line) 4)
         (let ([t (string-trim line)])
           (and (string-prefix? "{%" t)
                (let-values ([(tag end) (read-mdoc-tag t 0)])
                  (and tag (= end (string-length t)) (memq (mdoc-tag-kind tag) '(open self close)) tag))))))

  ;; "text {% #id .c %}" -> (values "text" attrs), attrs '() without one
  (define (strip-annotation text)
    (if (not (markdoc-enabled?))
        (values text '())
        (let* ([t (string-trim-right text)] [n (string-length t)])
          (let loop ([i (- n 2)])
            (cond
              [(< i 0) (values text '())]
              [(and (char=? (string-ref t i) #\{) (char=? (string-ref t (+ i 1)) #\%))
               (let-values ([(tag end) (guard (c [#t (values #f #f)]) (read-mdoc-tag t i))])
                 (if (and tag (= end n) (eq? (mdoc-tag-kind tag) 'annotation))
                     (values (string-trim-right (substring t 0 i)) (markdoc-attrs (mdoc-tag-attrs tag)))
                     (values text '())))]
              [else (loop (- i 1))])))))

  ;; adds annotation attributes to an element (an id replaces the slug)
  (define (annotate node attrs)
    (if (null? attrs)
        node
        (let* ([has@ (and (pair? (cdr node)) (pair? (cadr node)) (eq? (car (cadr node)) '@))]
               [old (if has@ (cdr (cadr node)) '())]
               [kept (filter (lambda (a) (not (assq (car a) attrs))) old)])
          `(,(car node) (@ ,@kept ,@attrs) ,@(if has@ (cddr node) (cdr node))))))

  ;; The lines of an if's body, split at its own {% else %} lines (not ones
  ;; in nested ifs or code). -> ((condition-or-#t . lines) ...) after the
  ;; first branch's lines: (values first-lines branches)
  (define (split-else-lines lines)
    (let loop ([ls lines] [depth 0] [fence #f] [cur '()] [branches '()] [cond0 #f])
      (define (finish) (reverse (cons (cons cond0 (reverse cur)) branches)))
      (cond
        [(null? ls) (let ([all (finish)]) (values (cdar all) (cdr all)))]
        [fence (loop (cdr ls) depth (if (fence-end? (car ls) (car fence) (cdr fence)) #f fence) (cons (car ls) cur) branches cond0)]
        [(fence-start (car ls)) => (lambda (f) (loop (cdr ls) depth (cons (cadr f) (caddr f)) (cons (car ls) cur) branches cond0))]
        [(markdoc-line-tag (car ls))
         => (lambda (t)
              (cond
                [(and (= depth 0) (eq? (mdoc-tag-kind t) 'self) (eq? (mdoc-tag-name t) 'else))
                 (loop (cdr ls) depth #f '() (cons (cons cond0 (reverse cur)) branches)
                       (let ([v (mdoc-tag-value t)]) (if v (car v) #t)))]
                [else (loop (cdr ls)
                            (cond [(and (eq? (mdoc-tag-kind t) 'open) (eq? (mdoc-tag-name t) 'if)) (+ depth 1)]
                                  [(and (eq? (mdoc-tag-kind t) 'close) (eq? (mdoc-tag-name t) 'if)) (- depth 1)]
                                  [else depth])
                            #f (cons (car ls) cur) branches cond0)]))]
        [else (loop (cdr ls) depth #f (cons (car ls) cur) branches cond0)])))

  ;; the first branch whose condition holds: {% if a %} x {% else b /%} y {% else /%} z
  (define (choose-branch tag first rest)
    (if (markdoc-true? (markdoc-eval (markdoc-condition tag)))
        first
        (let loop ([bs rest])
          (cond [(null? bs) #f]
                [(or (eq? (caar bs) #t) (markdoc-true? (markdoc-eval (caar bs)))) (cdar bs)]
                [else (loop (cdr bs))]))))

  ;; A block tag starting at lines. -> (values nodes rest)
  (define (markdoc-block tag lines)
    (case (mdoc-tag-kind tag)
      [(close) (markdoc-fail "{% /~a %} closes nothing" (mdoc-tag-name tag))]
      [(self)
       (cond
         [(eq? (mdoc-tag-name tag) 'else) (markdoc-fail "{% else /%} outside {% if %}")]
         ;; chezstro-ui2.13
         [(and (eq? (mdoc-tag-name tag) 'partial) (not (assq 'partial (markdoc-tags))))
          (values (markdoc-partial tag) (cdr lines))]
         [else (values (list (markdoc-element tag '())) (cdr lines))])]
      [else
       (let ([name (mdoc-tag-name tag)])
         (let collect ([ls (cdr lines)] [body '()] [depth 0] [fence #f])
           (cond
             [(null? ls) (markdoc-fail "{% ~a %} is never closed with {% /~a %}" name name)]
             [fence (collect (cdr ls) (cons (car ls) body) depth (if (fence-end? (car ls) (car fence) (cdr fence)) #f fence))]
             [(fence-start (car ls)) => (lambda (f) (collect (cdr ls) (cons (car ls) body) depth (cons (cadr f) (caddr f))))]
             [(markdoc-line-tag (car ls))
              => (lambda (t)
                   (cond
                     [(and (eq? (mdoc-tag-kind t) 'close) (eq? (mdoc-tag-name t) name) (= depth 0))
                      (let ([body (reverse body)])
                        (values
                          (cond
                            [(eq? name 'if)
                             (let-values ([(first rest) (split-else-lines body)])
                               (parse-blocks (or (choose-branch tag first rest) '())))]
                            ;; chezstro-ui2.13
                            [(and (eq? name 'table) (not (assq 'table (markdoc-tags)))) (list (markdoc-table tag body))]
                            [else (list (markdoc-element tag (parse-blocks body)))])
                          (cdr ls)))]
                     [else
                      (collect (cdr ls) (cons (car ls) body)
                               (cond [(and (eq? (mdoc-tag-kind t) 'open) (eq? (mdoc-tag-name t) name)) (+ depth 1)]
                                     [(and (eq? (mdoc-tag-kind t) 'close) (eq? (mdoc-tag-name t) name)) (- depth 1)]
                                     [else depth])
                               #f)]))]
             [else (collect (cdr ls) (cons (car ls) body) depth #f)])))]))

;; chezstro-ui2.13
  ;; {% partial file="_header.mdoc" variables={title: "x"} /%}: another file's
  ;; Markdoc in place, its path relative to the file that uses it; it sees
  ;; this document's variables and its own.
  (define (markdoc-partial tag)
    (let* ([attrs (mdoc-tag-attrs tag)]
           [f (let ([a (assq 'file attrs)]) (and a (markdoc-eval (cdr a))))]
           [_ (unless (and (string? f) (not (string=? f "")))
                (markdoc-fail "{% partial %} needs file=\"name.mdoc\""))]
           [here (markdoc-file)]
           ;; /x is from the project's root, as in Astro; anything else from here
           [path (normalize-file-path
                   (cond [(string-prefix? "/" f) (if (markdoc-root) (path-join (markdoc-root) (substring f 1 (string-length f))) f)]
                         [here (path-join (path-parent here) f)]
                         [else f]))]
           [vars (let ([a (assq 'variables attrs)]) (if a (markdoc-eval (cdr a)) '()))])
      (unless (and (list? vars) (for-all (lambda (p) (and (pair? p) (symbol? (car p)))) vars))
        (markdoc-fail "partial ~a: variables are written {name: value}" f))
      (unless (file-regular? path)
        (markdoc-fail "partial ~a: no file ~a (~a)" f path
                      (if (string-prefix? "/" f) "a path starting with / is from the project's root"
                          "a partial's path is relative to the file that uses it")))
      (when (member path (markdoc-partials))
        (markdoc-fail "partial ~a includes itself~a" f
                      (if (null? (markdoc-partials)) ""
                          (format " (through ~a)" (string-join (reverse (markdoc-partials)) " -> ")))))
      (parameterize ([markdoc-partials (cons path (markdoc-partials))]
                     [markdoc-file path]
                     [markdoc-variables (append vars (markdoc-variables))]
                     ;; its own document: its own [link]: definitions
                     [link-refs (make-hashtable string-hash string=?)])
        (let ([text (drop-frontmatter (let ([s (read-file-string path)]) (if (string? s) s "")))])
          ;; an error inside names the partial
          (guard (c [(and (message-condition? c) (not (string-prefix? "in partial " (condition-message c))))
                     (raise (condition (make-error) (make-who-condition (if (who-condition? c) (condition-who c) 'markdoc))
                                       (make-message-condition (format "in partial ~a: ~a" path (condition-message c)))))])
            (parse-blocks (collect-link-definitions
                            (map expand-tabs (string-split (string-replace-all text "\r\n" "\n") #\newline)))))))))

  ;; a/./b/../c -> a/c (a leading .. stays)
  (define (normalize-file-path p)
    (let* ([abs? (string-prefix? "/" p)]
           [segs (let loop ([ss (string-split p #\/)] [acc '()])
                   (cond [(null? ss) (reverse acc)]
                         [(member (car ss) '("" ".")) (loop (cdr ss) acc)]
                         [(and (string=? (car ss) "..") (pair? acc) (not (string=? (car acc) ".."))) (loop (cdr ss) (cdr acc))]
                         [else (loop (cdr ss) (cons (car ss) acc))]))])
      (string-append (if abs? "/" "") (string-join segs "/"))))

  ;; a partial's own frontmatter isn't content
  (define (drop-frontmatter text)
    (if (or (string-prefix? "---\n" text) (string-prefix? "---\r\n" text))
        (let loop ([i 3])
          (let ([e (string-contains text "\n---" i)])
            (cond [(not e) text]
                  [(let ([k (+ e 4)]) (or (= k (string-length text)) (memv (string-ref text k) '(#\newline #\return))))
                   (let ([k (+ e 4)]) (if (= k (string-length text)) "" (substring text (+ k 1) (string-length text))))]
                  [else (loop (+ e 1))])))
        text))

  ;; {% table %} * a * b --- * c * d {% /table %}: rows are lists, split at
  ;; thematic breaks (---, ***, ___) at the left edge, not in code or a cell;
  ;; {% if %} blocks at the left edge may hold rows.
  (define (markdoc-table tag lines)
    (define (top? l) (< (leading-spaces l) 2))
    ;; {% if %} ... {% /if %} at the left edge, replaced by its chosen lines
    (define (expand-ifs lines)
      (let loop ([ls lines] [acc '()] [fence #f])
        (cond
          [(null? ls) (reverse acc)]
          [fence (loop (cdr ls) (cons (car ls) acc) (if (fence-end? (car ls) (car fence) (cdr fence)) #f fence))]
          [(fence-start (car ls)) => (lambda (f) (loop (cdr ls) (cons (car ls) acc) (cons (cadr f) (caddr f))))]
          [(and (top? (car ls)) (markdoc-line-tag (car ls)))
           => (lambda (t)
                (if (and (eq? (mdoc-tag-kind t) 'open) (eq? (mdoc-tag-name t) 'if))
                    (let collect ([ls (cdr ls)] [body '()] [depth 0] [fence #f])
                      (cond
                        [(null? ls) (markdoc-fail "{% if %} is never closed with {% /if %}")]
                        [fence (collect (cdr ls) (cons (car ls) body) depth (if (fence-end? (car ls) (car fence) (cdr fence)) #f fence))]
                        [(fence-start (car ls)) => (lambda (f) (collect (cdr ls) (cons (car ls) body) depth (cons (cadr f) (caddr f))))]
                        [(markdoc-line-tag (car ls))
                         => (lambda (u)
                              (cond
                                [(and (eq? (mdoc-tag-kind u) 'close) (eq? (mdoc-tag-name u) 'if) (= depth 0))
                                 (let-values ([(first rest) (split-else-lines (reverse body))])
                                   (loop (cdr ls) (append (reverse (expand-ifs (or (choose-branch t first rest) '()))) acc) #f))]
                                [else (collect (cdr ls) (cons (car ls) body)
                                               (cond [(and (eq? (mdoc-tag-kind u) 'open) (eq? (mdoc-tag-name u) 'if)) (+ depth 1)]
                                                     [(and (eq? (mdoc-tag-kind u) 'close) (eq? (mdoc-tag-name u) 'if)) (- depth 1)]
                                                     [else depth])
                                               #f)]))]
                        [else (collect (cdr ls) (cons (car ls) body) depth #f)]))
                    (loop (cdr ls) (cons (car ls) acc) #f)))]
          [else (loop (cdr ls) (cons (car ls) acc) #f)])))
    (define (rows lines)
      (let loop ([ls lines] [cur '()] [acc '()] [fence #f])
        (cond
          [(null? ls) (reverse (cons (reverse cur) acc))]
          [fence (loop (cdr ls) (cons (car ls) cur) acc (if (fence-end? (car ls) (car fence) (cdr fence)) #f fence))]
          [(fence-start (car ls)) => (lambda (f) (loop (cdr ls) (cons (car ls) cur) acc (cons (cadr f) (caddr f))))]
          [(and (top? (car ls)) (thematic-break? (car ls))) (loop (cdr ls) '() (cons (reverse cur) acc) #f)]
          [else (loop (cdr ls) (cons (car ls) cur) acc #f)])))
    (define (cells lines)
      (let ([nodes (filter (lambda (x) (not (and (string? x) (string=? (string-trim x) "")))) (parse-blocks lines))])
        (cond
          [(null? nodes) #f]
          [(and (= (length nodes) 1) (pair? (car nodes)) (memq (caar nodes) '(ul ol)))
           (map (lambda (li) (if (and (pair? li) (eq? (car li) 'li)) (cdr li) (list li)))
                (filter pair? (cdar nodes)))]
          [else (markdoc-fail "{% table %}: each row is a list (* cell), and rows are split by ---")])))
    (when (mdoc-tag-value tag) (markdoc-fail "{% table %} takes no value"))
    (let* ([all (map cells (rows (expand-ifs lines)))]
           ;; an empty first row (--- first) is an empty head, as in Markdoc
           [head (and (pair? all) (car all))]
           [body (filter values (if (pair? all) (cdr all) '()))]
           [attrs (markdoc-attrs (mdoc-tag-attrs tag))])
      (when (and (not head) (null? body)) (markdoc-fail "{% table %} is empty"))
      `(table ,@(if (null? attrs) '() `((@ ,@attrs)))
         (thead ,@(if head `((tr ,@(map (lambda (c) `(th ,@c)) head))) '()))
         ,@(if (null? body) '()
               `((tbody ,@(map (lambda (r) `(tr ,@(map (lambda (c) `(td ,@c)) r))) body)))))))

  (define (markdoc-condition tag)
    (let ([v (mdoc-tag-value tag)])
      (unless v (markdoc-fail "{% if %} needs a condition: {% if $flag %}"))
      (car v)))

  ;; An inline tag at s[i]. -> (values nodes end) or (values #f #f)
  (define (markdoc-inline s i parse)
    (let-values ([(tag end) (read-mdoc-tag s i)])
      (if (not tag)
          (values #f #f)
          (case (mdoc-tag-kind tag)
            [(var) (values (markdoc-nodes (markdoc-eval (mdoc-tag-value tag))) end)]
            [(self)
             (when (eq? (mdoc-tag-name tag) 'else) (markdoc-fail "{% else /%} outside {% if %}"))
             ;; chezstro-ui2.13
             (when (and (eq? (mdoc-tag-name tag) 'partial) (not (assq 'partial (markdoc-tags))))
               (markdoc-fail "{% partial /%} goes on a line of its own"))
             (values (list (markdoc-element tag '())) end)]
            [(close) (markdoc-fail "{% /~a %} closes nothing" (mdoc-tag-name tag))]
            [(annotation) (values '() end)]   ; mid-line: ignored
            [else
             ;; find the matching close in the rest of s, splitting at a top-level else
             (let ([name (mdoc-tag-name tag)] [n (string-length s)])
               ;; elses: ((start end condition-or-#t) ...) newest first
               (let scan ([k end] [depth 0] [elses '()])
                 (cond
                   [(>= k n) (markdoc-fail "{% ~a %} is never closed with {% /~a %}" name name)]
                   ;; a code span is text: no tags in it
                   [(char=? (string-ref s k) #\`)
                    (let* ([run (char-run s k #\`)] [e (find-backticks s (+ k run) run)])
                      (scan (if e (+ e run) (+ k run)) depth elses))]
                   [(and (char=? (string-ref s k) #\{) (< (+ k 1) n) (char=? (string-ref s (+ k 1)) #\%))
                    (let-values ([(t e) (guard (c [#t (values #f #f)]) (read-mdoc-tag s k))])
                      (cond
                        [(not t) (scan (+ k 2) depth elses)]
                        [(and (eq? (mdoc-tag-kind t) 'close) (eq? (mdoc-tag-name t) name) (= depth 0))
                         (let ([inner (lambda (a b) (parse (substring s a b)))])
                           (values
                             (if (eq? name 'if)
                                 ;; branches: (from to condition)
                                 (let* ([es (reverse elses)]
                                        [first-end (if (pair? es) (car (car es)) k)]
                                        [rest (let loop ([es es])
                                                (if (null? es) '()
                                                    (cons (cons (caddr (car es)) (list (cadr (car es)) (if (pair? (cdr es)) (car (cadr es)) k)))
                                                          (loop (cdr es)))))]
                                        [pick (choose-branch tag (list end first-end) rest)])
                                   (if pick (inner (car pick) (cadr pick)) '()))
                                 (list (markdoc-element tag (inner end k))))
                             e))]
                        [(and (eq? (mdoc-tag-kind t) 'open) (eq? (mdoc-tag-name t) name)) (scan e (+ depth 1) elses)]
                        [(and (eq? (mdoc-tag-kind t) 'close) (eq? (mdoc-tag-name t) name)) (scan e (- depth 1) elses)]
                        [(and (eq? name 'if) (= depth 0) (eq? (mdoc-tag-kind t) 'self) (eq? (mdoc-tag-name t) 'else))
                         (scan e depth (cons (list k e (let ([v (mdoc-tag-value t)]) (if v (car v) #t))) elses))]
                        [else (scan e depth elses)]))]
                   [else (scan (+ k 1) depth elses)])))]))))

  ;; ============================================================ blocks

  ;; chezstro-x8u: procedures nodes -> nodes run on every result (integrations)
  (define markdown-transforms (make-thread-parameter '()))   ; chezstro-pfu.7.1: per thread

  (define (markdown->sxml text)
    (let ([nodes (parameterize ([heading-ids (make-hashtable string-hash string=?)]
                                [link-refs (make-hashtable string-hash string=?)])
                   (parse-blocks (collect-link-definitions
                                   (map expand-tabs (string-split (string-replace-all text "\r\n" "\n") #\newline)))))])
      (fold-left (lambda (ns f)
                   (let ([r (f ns)])
                     (unless (list? r) (error 'transform-markdown "a transform-markdown hook must return a list of nodes" r))
                     r))
                 nodes (markdown-transforms))))

  (define (atx-heading line)
    ;; -> (level . text) or #f
    (let* ([sp (leading-spaces line)])
      (and (< sp 4)
           (let* ([s (substring line sp (string-length line))]
                  [k (char-run s 0 #\#)])
             (and (<= 1 k 6)
                  (or (= k (string-length s)) (char=? (string-ref s k) #\space))
                  (let* ([t (string-trim (substring s k (string-length s)))]
                         ;; strip a closing run of #'s
                         [t (let loop ([e (string-length t)])
                              (if (and (> e 0) (char=? (string-ref t (- e 1)) #\#)) (loop (- e 1))
                                  (if (or (= e 0) (char=? (string-ref t (- e 1)) #\space) (= e (string-length t)))
                                      (string-trim (substring t 0 e))
                                      t)))])
                    (cons k t)))))))

  (define (thematic-break? line)
    (let ([s (string-trim line)])
      (and (< (leading-spaces line) 4)
           (>= (string-length s) 3)
           (let ([c (string-ref s 0)])
             (and (memv c '(#\- #\* #\_))
                  (for-all (lambda (x) (or (char=? x c) (char=? x #\space))) (string->list s))
                  (>= (length (filter (lambda (x) (char=? x c)) (string->list s))) 3))))))

  (define (fence-start line)
    ;; -> (indent char count info) or #f
    (let* ([sp (leading-spaces line)])
      (and (< sp 4)
           (< sp (string-length line))
           (let ([c (string-ref line sp)])
             (and (memv c '(#\` #\~))
                  (let ([k (char-run line sp c)])
                    (and (>= k 3)
                         (let ([info (string-trim (substring line (+ sp k) (string-length line)))])
                           (and (not (and (char=? c #\`) (string-index info #\`)))
                                (list sp c k info))))))))))

  (define (fence-end? line c k)
    (let ([sp (leading-spaces line)])
      (and (< sp 4)
           (>= (char-run line sp c) k)
           (string-blank? (substring line (+ sp (char-run line sp c)) (string-length line))))))

  (define (blockquote-line? line)
    (let ([sp (leading-spaces line)])
      (and (< sp 4) (< sp (string-length line)) (char=? (string-ref line sp) #\>))))

  (define (strip-blockquote line)
    (let* ([sp (leading-spaces line)]
           [rest (substring line (+ sp 1) (string-length line))])
      (if (string-prefix? " " rest) (substring rest 1 (string-length rest)) rest)))

  ;; -> (ordered? start content-indent marker-char rest) or #f
  (define (list-marker line)
    (let ([sp (leading-spaces line)] [n (string-length line)])
      (and (< sp 4) (< sp n)
           (let ([c (string-ref line sp)])
             (cond
               [(memv c '(#\- #\* #\+))
                (let ([after (+ sp 1)])
                  (cond
                    [(= after n) (list #f #f (+ sp 2) c "")]
                    [(char=? (string-ref line after) #\space)
                     (let* ([ws (leading-spaces (substring line after n))]
                            [ci (if (> ws 4) (+ after 1) (+ after ws))])
                       (list #f #f ci c (substring line (min ci n) n)))]
                    [else #f]))]
               [(char-numeric? c)
                (let loop ([j sp])
                  (cond
                    [(and (< j n) (char-numeric? (string-ref line j)) (< (- j sp) 9)) (loop (+ j 1))]
                    [(and (< j n) (memv (string-ref line j) '(#\. #\))))
                     (let ([start (string->number (substring line sp j))]
                           [after (+ j 1)]
                           [delim (string-ref line j)])
                       (cond
                         [(= after n) (list #t start (+ after 1) delim "")]
                         [(char=? (string-ref line after) #\space)
                          (let* ([ws (leading-spaces (substring line after n))]
                                 [ci (if (> ws 4) (+ after 1) (+ after ws))])
                            (list #t start ci delim (substring line (min ci n) n)))]
                         [else #f]))]
                    [else #f]))]
               [else #f])))))

  (define block-tags
    '("address" "article" "aside" "base" "blockquote" "body" "caption" "center" "col"
      "colgroup" "dd" "details" "dialog" "dir" "div" "dl" "dt" "fieldset" "figcaption"
      "figure" "footer" "form" "frame" "frameset" "h1" "h2" "h3" "h4" "h5" "h6" "head"
      "header" "hr" "html" "iframe" "legend" "li" "link" "main" "menu" "menuitem" "nav"
      "noframes" "ol" "optgroup" "option" "p" "param" "pre" "script" "search" "section"
      "style" "summary" "table" "tbody" "td" "template" "textarea" "tfoot" "th" "thead"
      "title" "tr" "track" "ul"))

  ;; Kind of HTML block a line starts: 'comment (ends at -->), 'block (ends at
  ;; a blank line), 'lone (a line holding only one tag; cannot interrupt a
  ;; paragraph), or #f. Lines starting with inline HTML stay paragraphs.
  (define (html-block-kind line)
    (let ([s (string-trim line)])
      (and (< (leading-spaces line) 4)
           (>= (string-length s) 2)
           (char=? (string-ref s 0) #\<)
           (cond
             [(string-prefix? "<!--" s) 'comment]
             [(memv (string-ref s 1) '(#\! #\?)) 'block]
             [else
              (let* ([start (if (char=? (string-ref s 1) #\/) 2 1)]
                     [n (string-length s)]
                     [end (let loop ([j start])
                            (if (and (< j n) (or (char-alphabetic? (string-ref s j)) (char-numeric? (string-ref s j))
                                                 (char=? (string-ref s j) #\-)))
                                (loop (+ j 1)) j))]
                     [name (string-downcase (substring s start end))])
                (cond
                  [(or (= end start) (not (char-alphabetic? (string-ref s start)))) #f]
                  [(and (< end n) (not (memv (string-ref s end) '(#\space #\> #\/ #\tab)))) #f]
                  [(member name block-tags) 'block]
                  [(eqv? (scan-inline-tag s 0) n) 'lone]
                  [else #f]))]))))

  (define (html-block-start? line)
    (let ([k (html-block-kind line)]) (and k (not (eq? k 'lone)))))

  (define (table-delimiter-row? line)
    (let ([s (string-trim line)])
      (and (string-index s #\-)
           (for-all (lambda (c) (memv c '(#\| #\- #\: #\space))) (string->list s))
           (or (string-index s #\|) #f))))

  (define (split-table-row line)
    (let* ([s (string-trim line)]
           [s (if (string-prefix? "|" s) (substring s 1 (string-length s)) s)]
           [s (if (and (string-suffix? "|" s) (not (string-suffix? "\\|" s))) (substring s 0 (- (string-length s) 1)) s)])
      ;; split on unescaped pipes
      (let loop ([cs (string->list s)] [cur '()] [acc '()])
        (cond
          [(null? cs) (reverse (cons (string-trim (list->string (reverse cur))) acc))]
          [(and (char=? (car cs) #\\) (pair? (cdr cs)) (char=? (cadr cs) #\|))
           (loop (cddr cs) (cons #\| cur) acc)]
          [(char=? (car cs) #\|) (loop (cdr cs) '() (cons (string-trim (list->string (reverse cur))) acc))]
          [else (loop (cdr cs) (cons (car cs) cur) acc)]))))

  (define (table-start? lines)
    (and (pair? lines) (pair? (cdr lines))
         (string-index (car lines) #\|)
         (table-delimiter-row? (cadr lines))
         (= (length (split-table-row (car lines))) (length (split-table-row (cadr lines))))))

  ;; Does this line interrupt a paragraph?
  (define (interrupts-paragraph? line)
    (or (atx-heading line)
        (mdx-block-start? line)
        (markdoc-line-tag line)   ; chezstro-2tg.6
        (thematic-break? line)
        (fence-start line)
        (blockquote-line? line)
        (html-block-start? line)
        (let ([m (list-marker line)])
          (and m (not (string-blank? (list-ref m 4)))
               (or (not (car m)) (eqv? (cadr m) 1))))))

  (define (parse-blocks lines)
    (let loop ([lines lines] [acc '()])
      (cond
        [(null? lines) (reverse acc)]
        [(blank? (car lines)) (loop (cdr lines) acc)]
        ;; chezstro-2tg.6: Markdoc block tags
        [(markdoc-line-tag (car lines))
         => (lambda (tag)
              (let-values ([(nodes rest) (markdoc-block tag lines)])
                (loop rest (append (reverse nodes) acc))))]
        ;; chezstro-kzs: MDX containers and block expressions
        [(container-start? (car lines))
         (let* ([t (string-trim (car lines))]
                [p (open-string-input-port (substring t 3 (string-length t)))]
                [head (guard (c [#t (mdx-fail "bad container opener: ~a" t)]) (read p))])
           (unless (and (pair? head) (symbol? (car head)))
             (mdx-fail "container opener must be an element like :::(Callout (@ (type \"tip\"))): ~a" t))
           ;; chezstro-xm6: ::: inside fenced code does not count
           (let collect ([ls (cdr lines)] [body '()] [depth 0] [fence #f])
             (cond
               [(null? ls) (mdx-fail "container ~a is never closed with :::" t)]
               [fence
                (collect (cdr ls) (cons (car ls) body) depth
                         (if (fence-end? (car ls) (car fence) (cdr fence)) #f fence))]
               [(fence-start (car ls))
                => (lambda (f) (collect (cdr ls) (cons (car ls) body) depth (cons (cadr f) (caddr f))))]
               [(and (container-close? (car ls)) (= depth 0))
                (let ([node (append (mdx-value head) (parse-blocks (reverse body)))])
                  (loop (cdr ls) (cons node acc)))]
               [else
                (collect (cdr ls) (cons (car ls) body)
                         (cond [(string-prefix? ":::(" (string-trim-left (car ls))) (+ depth 1)]
                               [(container-close? (car ls)) (- depth 1)]
                               [else depth])
                         #f)])))]
        [(let-values ([(d rest) (mdx-block-expr lines)]) (and d (cons d rest)))
         => (lambda (r) (loop (cdr r) (cons (mdx-value (car r)) acc)))]
        [(fence-start (car lines))
         => (lambda (f)
              (let ([indent (car f)] [c (cadr f)] [k (caddr f)] [info (cadddr f)])
                (let collect ([ls (cdr lines)] [body '()])
                  (if (or (null? ls) (fence-end? (car ls) c k))
                      (let* ([text (string-join (map (lambda (l) (drop-spaces l indent)) (reverse body)) "\n")]
                             [text (if (null? body) "" (string-append text "\n"))]
                             ;; chezstro-9yf: highlighted, with {lines} and title= from the info string
                             [node (code-block text info)])
                        (loop (if (null? ls) ls (cdr ls)) (cons node acc)))
                      (collect (cdr ls) (cons (car ls) body))))))]
        [(atx-heading (car lines))
         => (lambda (h)
              (let* ([tag (string->symbol (string-append "h" (number->string (car h))))]
                     [ann '()]   ; chezstro-2tg.6: {% #id .class %} at the end
                     [inl (let-values ([(text attrs) (strip-annotation (cdr h))]) (set! ann attrs) (parse-inline text))]
                     [id (if (assq 'id ann)
                             (let ([id (cadr (assq 'id ann))]) (hashtable-set! (heading-ids) id #t) id)
                             (unique-id (slugify (sxml-text inl))))])
                (loop (cdr lines) (cons (annotate `(,tag (@ (id ,id)) ,@inl) ann) acc))))]
        [(thematic-break? (car lines)) (loop (cdr lines) (cons '(hr) acc))]
        [(blockquote-line? (car lines))
         (let collect ([ls lines] [body '()])
           (if (and (pair? ls)
                    (or (blockquote-line? (car ls))
                        ;; lazy continuation of a quoted paragraph
                        (and (not (blank? (car ls))) (pair? body) (not (blank? (car body)))
                             (not (interrupts-paragraph? (car ls))))))
               (collect (cdr ls) (cons (if (blockquote-line? (car ls)) (strip-blockquote (car ls)) (car ls)) body))
               (loop ls (cons `(blockquote ,@(parse-blocks (reverse body))) acc))))]
        [(list-marker (car lines))
         => (lambda (m)
              (let-values ([(node rest) (parse-list lines m)])
                (loop rest (cons node acc))))]
        [(>= (leading-spaces (car lines)) 4)
         (let collect ([ls lines] [body '()])
           (if (and (pair? ls) (or (>= (leading-spaces (car ls)) 4) (blank? (car ls))))
               (collect (cdr ls) (cons (drop-spaces (car ls) 4) body))
               (let* ([body (let trim ([b body]) (if (and (pair? b) (blank? (car b))) (trim (cdr b)) b))])
                 (loop ls (cons (code-block (string-append (string-join (reverse body) "\n") "\n") "") acc)))))]
        [(html-block-kind (car lines))
         => (lambda (kind)
              (let collect ([ls lines] [body '()])
                (cond
                  [(and (eq? kind 'comment) (pair? ls) (string-contains (car ls) "-->"))
                   (loop (cdr ls) (cons `(*raw* ,(string-append (string-join (reverse (cons (car ls) body)) "\n") "\n")) acc))]
                  [(and (pair? ls) (or (eq? kind 'comment) (not (blank? (car ls)))))
                   (collect (cdr ls) (cons (car ls) body))]
                  [else (loop ls (cons `(*raw* ,(string-append (string-join (reverse body) "\n") "\n")) acc))])))]
        [(table-start? lines)
         (let* ([header (split-table-row (car lines))]
                [aligns (map (lambda (cell)
                               (let ([l (string-prefix? ":" cell)] [r (string-suffix? ":" cell)])
                                 (cond [(and l r) "center"] [r "right"] [l "left"] [else #f])))
                             (split-table-row (cadr lines)))]
                [cell (lambda (tag text align)
                        (if align
                            ;; chezstro-ui2.8: GFM's align, which a CSP allows
                            `(,tag (@ (align ,align)) ,@(parse-inline text))
                            `(,tag ,@(parse-inline text))))]
                [ncols (length header)])
           (let collect ([ls (cddr lines)] [rows '()])
             (if (and (pair? ls) (not (blank? (car ls))) (string-index (car ls) #\|))
                 (collect (cdr ls) (cons (split-table-row (car ls)) rows))
                 (let ([fit (lambda (row)
                              (let ([n (length row)])
                                (cond [(= n ncols) row]
                                      [(> n ncols) (list-head row ncols)]
                                      [else (append row (make-list (- ncols n) ""))])))])
                   (loop ls
                         (cons `(table
                                 (thead (tr ,@(map (lambda (h a) (cell 'th h a)) header aligns)))
                                 ,@(if (null? rows) '()
                                       `((tbody ,@(map (lambda (r) `(tr ,@(map (lambda (d a) (cell 'td d a)) (fit r) aligns)))
                                                        (reverse rows))))))
                               acc))))))]
        [else
         (let collect ([ls (cdr lines)] [body (list (car lines))])
           (cond
             ;; chezstro-cda: setext heading (text underlined with === or ---)
             [(and (pair? ls) (setext-underline (car ls)))
              => (lambda (level)
                   (let* ([text (string-trim (string-join (map string-trim-left (reverse body)) "\n"))]
                          [inl (parse-inline text)]
                          [tag (if (= level 1) 'h1 'h2)])
                     (loop (cdr ls) (cons `(,tag (@ (id ,(unique-id (slugify (sxml-text inl))))) ,@inl) acc))))]
             [(and (pair? ls) (not (blank? (car ls))) (not (interrupts-paragraph? (car ls))))
              (collect (cdr ls) (cons (car ls) body))]
             [else
              (let-values ([(text ann) (strip-annotation (string-join (map string-trim-left (reverse body)) "\n"))])   ; chezstro-2tg.6
                (loop ls (cons (annotate `(p ,@(parse-inline (string-trim-right text))) ann) acc)))]))])))

  (define (same-list-type? m1 m2)
    (and (eq? (car m1) (car m2)) (char=? (cadddr m1) (cadddr m2))))

  ;; Returns (values list-node remaining-lines).
  (define (parse-list lines first-marker)
    (let ([ordered? (car first-marker)] [start (cadr first-marker)])
      (let item-loop ([lines lines] [items '()] [loose? #f])
        (let ([m (and (pair? lines) (list-marker (car lines)))])
          (if (and m (same-list-type? m first-marker) (not (thematic-break? (car lines))))
              (let ([ci (caddr m)])
                ;; collect the item's lines
                (let collect ([ls (cdr lines)] [body (list (list-ref m 4))] [saw-blank? #f] [inner-blank? #f])
                  (cond
                    [(null? ls) (finish-item (reverse body) ls items loose? inner-blank? item-loop)]
                    [(blank? (car ls)) (collect (cdr ls) (cons "" body) #t inner-blank?)]
                    [(>= (leading-spaces (car ls)) ci)
                     (collect (cdr ls) (cons (drop-spaces (car ls) ci) body) #f (or inner-blank? saw-blank?))]
                    [(and (not saw-blank?) (not (interrupts-paragraph? (car ls))) (not (list-marker (car ls))))
                     ;; lazy paragraph continuation
                     (collect (cdr ls) (cons (car ls) body) #f inner-blank?)]
                    [else
                     ;; item ends; a blank line before a following sibling makes the list loose
                     (let ([sibling? (let ([m2 (list-marker (car ls))]) (and m2 (same-list-type? m2 first-marker)))])
                       (finish-item (reverse body) ls items (or loose? (and saw-blank? sibling?)) inner-blank? item-loop))])))
              (values
                (let ([lis (map (lambda (blocks)
                                  `(li ,@(if loose?
                                             blocks
                                             (apply append
                                                    (map (lambda (b) (if (and (pair? b) (eq? (car b) 'p)) (cdr b) (list b)))
                                                         blocks)))))
                                (reverse items))])
                  (if ordered?
                      (if (and start (not (= start 1))) `(ol (@ (start ,start)) ,@lis) `(ol ,@lis))
                      `(ul ,@lis)))
                lines))))))

  (define (finish-item body rest items loose? inner-blank? k)
    (let* ([body (let trim ([b (reverse body)]) (if (and (pair? b) (blank? (car b))) (trim (cdr b)) b))]
           [blocks (parse-blocks (reverse body))]
           ;; blank line between two blocks inside one item -> loose
           [loose? (or loose? (and inner-blank? (> (length blocks) 1)))])
      (k rest (cons blocks items) loose?)))

  ;; ============================================================ inlines

  (define (punct? c) (and (char? c) (memv c (string->list "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~"))))

  ;; Find a closing backtick run of exactly k starting at i. -> index or #f
  (define (find-backticks s i k)
    (let ([n (string-length s)])
      (let loop ([j i])
        (cond
          [(>= j n) #f]
          [(char=? (string-ref s j) #\`)
           (let ([r (char-run s j #\`)])
             (if (= r k) j (loop (+ j r))))]
          [else (loop (+ j 1))]))))

  ;; Find the matching close bracket for the `[` at i (nesting, escapes, code).
  (define (find-bracket-close s i open close)
    (let ([n (string-length s)])
      (let loop ([j (+ i 1)] [depth 0])
        (cond
          [(>= j n) #f]
          [(char=? (string-ref s j) #\\) (loop (+ j 2) depth)]
          [(char=? (string-ref s j) #\`)
           (let* ([k (char-run s j #\`)] [e (find-backticks s (+ j k) k)])
             (if e (loop (+ e k) depth) (loop (+ j k) depth)))]
          [(char=? (string-ref s j) open) (loop (+ j 1) (+ depth 1))]
          [(char=? (string-ref s j) close) (if (= depth 0) j (loop (+ j 1) (- depth 1)))]
          [else (loop (+ j 1) depth)]))))

  ;; Closing emphasis run of exactly k chars c at or after i.
  (define (find-emph-close s i c k)
    (let ([n (string-length s)])
      (let loop ([j i])
        (cond
          [(>= j n) #f]
          [(char=? (string-ref s j) #\\) (loop (+ j 2))]
          [(char=? (string-ref s j) #\`)
           (let* ([r (char-run s j #\`)] [e (find-backticks s (+ j r) r)])
             (if e (loop (+ e r)) (loop (+ j r))))]
          [(char=? (string-ref s j) c)
           (let ([r (char-run s j c)])
             (if (and (= r k)
                      (> j i)
                      (not (char-whitespace? (string-ref s (- j 1))))
                      (or (char=? c #\*)
                          (= (+ j r) n)
                          (not (char-alphabetic? (string-ref s (+ j r))))))
                 j
                 (loop (+ j r))))]
          [else (loop (+ j 1))]))))

  ;; Parse "(dest "title")" starting at the `(` index. -> (values href title end) or #f values
  (define (parse-link-dest s i)
    (let ([close (find-bracket-close s i #\( #\))])
      (if (not close)
          (values #f #f #f)
          (let* ([inner (string-trim (substring s (+ i 1) close))])
            (cond
              [(string-prefix? "<" inner)
               (let ([gt (string-index inner #\>)])
                 (if gt
                     (values (substring inner 1 gt)
                             (parse-title (string-trim (substring inner (+ gt 1) (string-length inner))))
                             (+ close 1))
                     (values #f #f #f)))]
              [else
               (let ([sp (let loop ([j 0]) (cond [(>= j (string-length inner)) #f]
                                                 [(char-whitespace? (string-ref inner j)) j]
                                                 [else (loop (+ j 1))]))])
                 (if sp
                     (values (substring inner 0 sp)
                             (parse-title (string-trim (substring inner sp (string-length inner))))
                             (+ close 1))
                     (values inner #f (+ close 1))))])))))

  (define (parse-title t)
    (and (>= (string-length t) 2)
         (memv (string-ref t 0) '(#\" #\' #\())
         (substring t 1 (- (string-length t) 1))))

  (define (unescape-link s)
    (let loop ([cs (string->list s)] [acc '()])
      (cond [(null? cs) (list->string (reverse acc))]
            [(and (char=? (car cs) #\\) (pair? (cdr cs)) (punct? (cadr cs))) (loop (cddr cs) (cons (cadr cs) acc))]
            [else (loop (cdr cs) (cons (car cs) acc))])))

  (define (scan-inline-tag s i)
    ;; `<` at i; return end index (exclusive) of an HTML tag/comment, or #f
    (let ([n (string-length s)])
      (and (< (+ i 1) n)
           (let ([c (string-ref s (+ i 1))])
             (cond
               [(string-prefix? "<!--" (substring s i (min n (+ i 4))))
                (let ([e (string-contains s "-->" (+ i 4))]) (and e (+ e 3)))]
               [(or (char-alphabetic? c) (char=? c #\/))
                (let loop ([j (+ i 1)] [q #f])
                  (cond [(>= j n) #f]
                        [(and q (char=? (string-ref s j) q)) (loop (+ j 1) #f)]
                        [q (loop (+ j 1) q)]
                        [(memv (string-ref s j) '(#\" #\')) (loop (+ j 1) (string-ref s j))]
                        [(char=? (string-ref s j) #\>) (+ j 1)]
                        [(char=? (string-ref s j) #\<) #f]
                        [else (loop (+ j 1) #f)]))]
               [else #f])))))

  (define (scan-autolink s i)
    ;; `<` at i; return (values url end) or (values #f #f)
    (let ([gt (string-index-from s #\> i)])
      (if gt
          (let ([url (substring s (+ i 1) gt)])
            (if (and (not (string-index url #\space))
                     (or (string-prefix? "http://" url) (string-prefix? "https://" url) (string-prefix? "mailto:" url)))
                (values url (+ gt 1))
                (values #f #f)))
          (values #f #f))))

  (define (scan-entity s i)
    (let ([semi (string-index-from s #\; i)])
      (and semi (< (- semi i) 32) (> (- semi i) 1)
           (for-all (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (char=? c #\#)))
                    (string->list (substring s (+ i 1) semi)))
           (+ semi 1))))

  (define (parse-inline s)
    (let ([n (string-length s)])
      (let loop ([i 0] [buf '()] [acc '()])
        (define (flush) (if (null? buf) acc (cons (list->string (reverse buf)) acc)))
        (define (emit node next) (loop next '() (cons node (flush))))
        (if (>= i n)
            (reverse (flush))
            (let ([c (string-ref s i)])
              (cond
                ;; chezstro-2tg.6: inline Markdoc tags and variables
                [(and (char=? c #\{) (markdoc-enabled?) (< (+ i 1) n) (char=? (string-ref s (+ i 1)) #\%)
                      ;; a {% that nothing closes is text
                      (string-contains s "%}" (+ i 2)))
                 (let-values ([(nodes end) (markdoc-inline s i parse-inline)])
                   (if nodes
                       (loop end '() (append (reverse nodes) (flush)))
                       (loop (+ i 1) (cons c buf) acc)))]
                ;; chezstro-kzs: inline MDX expressions
                [(and (char=? c #\{) (mdx-enabled?)
                      (let-values ([(datum end) (read-mdx-expr s i)]) (and datum (cons datum end))))
                 => (lambda (r) (emit (mdx-value (car r)) (cdr r)))]
                ;; backslash escapes and hard breaks
                [(and (char=? c #\\) (< (+ i 1) n) (char=? (string-ref s (+ i 1)) #\newline))
                 (emit '(br) (+ i 2))]
                [(and (char=? c #\\) (< (+ i 1) n) (punct? (string-ref s (+ i 1))))
                 (loop (+ i 2) (cons (string-ref s (+ i 1)) buf) acc)]
                ;; code spans
                [(char=? c #\`)
                 (let* ([k (char-run s i #\`)] [e (find-backticks s (+ i k) k)])
                   (if e
                       (let* ([code (string-replace-all (substring s (+ i k) e) "\n" " ")]
                              [code (if (and (>= (string-length code) 2)
                                             (string-prefix? " " code) (string-suffix? " " code)
                                             (not (string-blank? code)))
                                        (substring code 1 (- (string-length code) 1))
                                        code)])
                         (emit `(code ,code) (+ e k)))
                       (loop (+ i k) (append (string->list (make-string k #\`)) buf) acc)))]
                ;; images and links
                [(or (char=? c #\[) (and (char=? c #\!) (< (+ i 1) n) (char=? (string-ref s (+ i 1)) #\[)))
                 (let* ([img? (char=? c #\!)]
                        [ob (if img? (+ i 1) i)]
                        [cb (find-bracket-close s ob #\[ #\])])
                   (define (make-link href title end)
                     (let ([label (parse-inline (substring s (+ ob 1) cb))])
                       (emit (if img?
                                 `(img (@ (src ,href) (alt ,(sxml-text label)) ,@(if title `((title ,title)) '())))
                                 `(a (@ (href ,href) ,@(if title `((title ,title)) '())) ,@label))
                             end)))
                   (define (ref-link)
                     ;; chezstro-cda: [text][label], [text][] and [text]
                     (let* ([refs (link-refs)]
                            [full (and cb (< (+ cb 1) n) (char=? (string-ref s (+ cb 1)) #\[)
                                       (let ([e (string-index-from s #\] (+ cb 2))]) e))]
                            [label (cond [(and full (> full (+ cb 2))) (substring s (+ cb 2) full)]
                                         [else (substring s (+ ob 1) cb)])]
                            [end (if full (+ full 1) (+ cb 1))]
                            [def (and refs (hashtable-ref refs (normalize-label label) #f))])
                       (and def (make-link (car def) (cdr def) end))))
                   (cond
                     [(and cb (< (+ cb 1) n) (char=? (string-ref s (+ cb 1)) #\())
                      (let-values ([(href title end) (parse-link-dest s (+ cb 1))])
                        (if href
                            (make-link (unescape-link href) title end)
                            (loop (+ i 1) (cons c buf) acc)))]
                     [(and cb (ref-link)) => (lambda (x) x)]
                     [else (loop (+ i 1) (cons c buf) acc)]))]
                ;; autolinks and inline HTML
                [(char=? c #\<)
                 (let-values ([(url end) (scan-autolink s i)])
                   (if url
                       (emit `(a (@ (href ,url)) ,(if (string-prefix? "mailto:" url) (substring url 7 (string-length url)) url)) end)
                       (let ([e (scan-inline-tag s i)])
                         (if e
                             (emit `(*raw* ,(substring s i e)) e)
                             (loop (+ i 1) (cons c buf) acc)))))]
                ;; entities pass through
                [(and (char=? c #\&) (scan-entity s i))
                 => (lambda (e) (emit `(*raw* ,(substring s i e)) e))]
                ;; strikethrough
                [(and (char=? c #\~) (= (char-run s i #\~) 2))
                 (let ([e (find-emph-close s (+ i 2) #\~ 2)])
                   (if e
                       (emit `(del ,@(parse-inline (substring s (+ i 2) e))) (+ e 2))
                       (loop (+ i 2) (cons #\~ (cons #\~ buf)) acc)))]
                ;; emphasis
                [(memv c '(#\* #\_))
                 (let* ([k (char-run s i c)]
                        [prev (and (> i 0) (string-ref s (- i 1)))]
                        [next (and (< (+ i k) n) (string-ref s (+ i k)))]
                        [opens? (and next (not (char-whitespace? next))
                                     (or (char=? c #\*) (not prev) (not (or (char-alphabetic? prev) (char-numeric? prev)))))]
                        [e (and opens? (<= k 3) (find-emph-close s (+ i k) c k))])
                   (if e
                       (let ([inner (parse-inline (substring s (+ i k) e))])
                         (emit (case k
                                 [(1) `(em ,@inner)]
                                 [(2) `(strong ,@inner)]
                                 [else `(strong (em ,@inner))])
                               (+ e k)))
                       (loop (+ i k) (append (string->list (make-string k c)) buf) acc)))]
                ;; line breaks: two trailing spaces -> <br>
                [(char=? c #\newline)
                 (let ([trailing (let count ([b buf] [k 0]) (if (and (pair? b) (char=? (car b) #\space)) (count (cdr b) (+ k 1)) k))])
                   (if (>= trailing 2)
                       (loop (+ i 1) '() (cons '(br) (let ([b (list-tail buf trailing)]) (if (null? b) acc (cons (list->string (reverse b)) acc)))))
                       (loop (+ i 1) (cons #\newline (list-tail buf trailing)) acc)))]
                [else (loop (+ i 1) (cons c buf) acc)]))))))

  ;; ============================================================ headings

  ;; List of alists ((depth . 2) (slug . "intro") (text . "Intro")) for a
  ;; rendered markdown tree, in document order (like Astro's `headings`).
  (define (markdown-headings nodes)
    (let walk ([nodes nodes])
      (apply append
             (map (lambda (node)
                    (cond
                      [(and (pair? node) (memq (car node) '(h1 h2 h3 h4 h5 h6)))
                       (list `((depth . ,(- (char->integer (string-ref (symbol->string (car node)) 1)) 48))
                               (slug . ,(sxml-attr node 'id ""))
                               (text . ,(sxml-text (sxml-children node)))))]
                      [(and (pair? node) (memq (car node) '(blockquote ul ol li)))
                       (walk (sxml-children node))]
                      [else '()]))
                  nodes))))
  )
