#!chezscheme
;; chezstro-9yf
;; Build-time syntax highlighting (no client JavaScript).
;;
;; (highlight-code code lang) -> list of (class . text) tokens
;; (code-block code info)    -> SXML <pre class="chz-code"> with one
;;                              <span class="line"> per line
;;
;; `info` is a fence info string: `js {2,4-6} title="app.js"` highlights
;; lines 2 and 4-6 and wraps the block in a <figure> with a caption.
;;
;; Token classes (short to keep pages small): c comment, s string, n number,
;; k keyword, f function, v variable, b builtin, l literal, t type, a
;; attribute, g tag, p property, u punctuation, o operator, i inserted,
;; d deleted. Themes are plain CSS over these classes (see theme-css).
(library (chezstro highlight)
  (export highlight-code code-block theme-css highlighting? known-language?
          parse-fence-info)
  (import (chezscheme) (chezstro util))

  ;; Builds may turn highlighting off (config `highlight`).
  (define highlighting? (make-thread-parameter #t))   ; chezstro-pfu.7.1: per thread

  ;; ============================================================ scanning

  (define (at? s i prefix)
    (let ([m (string-length prefix)])
      (and (<= (+ i m) (string-length s)) (string=? prefix (substring s i (+ i m))))))

  (define (ident-start? c) (or (char-alphabetic? c) (char=? c #\_) (char=? c #\$)))
  (define (ident-char? c) (or (char-alphabetic? c) (char-numeric? c) (char=? c #\_) (char=? c #\$)))

  (define (scan-while s i pred)
    (let loop ([j i]) (if (and (< j (string-length s)) (pred (string-ref s j))) (loop (+ j 1)) j)))

  (define (line-end s i) (or (string-index-from s #\newline i) (string-length s)))

  ;; End index of a string literal starting with quote q at i (escapes honored).
  (define (string-end s i q multiline?)
    (let ([n (string-length s)])
      (let loop ([j (+ i 1)])
        (cond
          [(>= j n) n]
          [(char=? (string-ref s j) #\\) (loop (+ j 2))]
          [(char=? (string-ref s j) q) (+ j 1)]
          [(and (not multiline?) (char=? (string-ref s j) #\newline)) j]
          [else (loop (+ j 1))]))))

  (define (number-end s i)
    ;; digits, hex/bin/octal prefixes, decimals, exponents, _ separators, suffixes
    (let ([n (string-length s)])
      (let loop ([j i] [prev #\0])
        (if (< j n)
            (let ([c (string-ref s j)])
              (cond
                [(or (char-alphabetic? c) (char-numeric? c) (char=? c #\_)) (loop (+ j 1) c)]
                [(and (char=? c #\.) (< (+ j 1) n) (char-numeric? (string-ref s (+ j 1)))) (loop (+ j 1) c)]
                [(and (memv c '(#\+ #\-)) (memv prev '(#\e #\E)) (not (at? s i "0x"))) (loop (+ j 1) c)]
                [else j]))
            j))))

  (define (next-non-space s i)
    (let ([j (scan-while s i (lambda (c) (memv c '(#\space #\tab))))])
      (and (< j (string-length s)) (string-ref s j))))

  (define (prev-non-space s i)
    (let loop ([j (- i 1)])
      (cond [(< j 0) #f]
            [(memv (string-ref s j) '(#\space #\tab)) (loop (- j 1))]
            [else (string-ref s j)])))

  ;; Token accumulator: merges runs of the same class.
  (define (make-emitter)
    (let ([acc '()])
      (values
        (lambda (class text)
          (unless (string=? text "")
            (if (and (pair? acc) (eq? (caar acc) class))
                (set-car! acc (cons class (string-append (cdar acc) text)))
                (set! acc (cons (cons class text) acc)))))
        (lambda () (reverse acc)))))

  ;; ------------------------------------------------------------ C family

  ;; A language config for the generic scanner.
  (define-record-type clike
    (fields line-comments block-comments quotes multiline-quotes
            keywords literals builtins types? decorators?))

  (define (scan-clike s cfg)
    (let-values ([(emit! done) (make-emitter)])
      (let ([n (string-length s)])
        (let loop ([i 0])
          (when (< i n)
            (let ([c (string-ref s i)])
              (cond
                ;; comments
                [(find (lambda (p) (at? s i p)) (clike-line-comments cfg))
                 (let ([e (line-end s i)]) (emit! 'c (substring s i e)) (loop e))]
                [(find (lambda (p) (at? s i (car p))) (clike-block-comments cfg))
                 => (lambda (p)
                      (let* ([e0 (string-contains s (cdr p) (+ i (string-length (car p))))]
                             [e (if e0 (+ e0 (string-length (cdr p))) n)])
                        (emit! 'c (substring s i e)) (loop e)))]
                ;; triple-quoted / multiline strings
                [(find (lambda (q) (at? s i q)) (clike-multiline-quotes cfg))
                 => (lambda (q)
                      (let* ([e0 (string-contains s q (+ i (string-length q)))]
                             [e (if e0 (+ e0 (string-length q)) n)])
                        (emit! 's (substring s i e)) (loop e)))]
                [(memv c (clike-quotes cfg))
                 (let ([e (string-end s i c (char=? c #\`))]) (emit! 's (substring s i e)) (loop e))]
                [(and (clike-decorators? cfg) (char=? c #\@) (< (+ i 1) n) (ident-start? (string-ref s (+ i 1))))
                 (let ([e (scan-while s (+ i 1) (lambda (c) (or (ident-char? c) (char=? c #\.))))])
                   (emit! 'f (substring s i e)) (loop e))]
                [(ident-start? c)
                 (let* ([e (scan-while s i ident-char?)]
                        [w (substring s i e)]
                        [class (cond
                                 [(member w (clike-keywords cfg)) 'k]
                                 [(member w (clike-literals cfg)) 'l]
                                 [(member w (clike-builtins cfg)) 'b]
                                 [(eqv? (next-non-space s e) #\() 'f]
                                 [(and (clike-types? cfg) (char-upper-case? (string-ref w 0))) 't]
                                 [(eqv? (prev-non-space s i) #\.) 'p]
                                 [else #f])])
                   (emit! class w) (loop e))]
                [(or (char-numeric? c) (and (char=? c #\.) (< (+ i 1) n) (char-numeric? (string-ref s (+ i 1)))))
                 (let ([e (number-end s i)]) (emit! 'n (substring s i e)) (loop e))]
                [(memv c '(#\{ #\} #\[ #\] #\( #\) #\; #\, #\.)) (emit! 'u (string c)) (loop (+ i 1))]
                [(memv c '(#\= #\+ #\- #\* #\/ #\< #\> #\! #\& #\| #\% #\^ #\~ #\? #\:))
                 (emit! 'o (string c)) (loop (+ i 1))]
                [else (emit! #f (string c)) (loop (+ i 1))]))))
        (done))))

  (define js-keywords
    '("async" "await" "break" "case" "catch" "class" "const" "continue" "debugger" "default"
      "delete" "do" "else" "export" "extends" "finally" "for" "from" "function" "get" "if"
      "import" "in" "instanceof" "let" "new" "of" "return" "set" "static" "super" "switch"
      "this" "throw" "try" "typeof" "var" "void" "while" "with" "yield" "as"))
  (define ts-extra '("interface" "type" "enum" "implements" "private" "public" "protected"
                     "readonly" "declare" "namespace" "abstract" "keyof" "satisfies"))
  (define js-literals '("true" "false" "null" "undefined" "NaN" "Infinity"))
  (define js-builtins '("console" "document" "window" "globalThis" "Math" "JSON" "Promise"
                        "Object" "Array" "String" "Number" "Boolean" "Map" "Set" "Symbol" "Error"))

  (define js (make-clike '("//") '(("/*" . "*/")) '(#\" #\' #\`) '()
                         js-keywords js-literals js-builtins #t #t))
  (define ts (make-clike '("//") '(("/*" . "*/")) '(#\" #\' #\`) '()
                         (append js-keywords ts-extra) js-literals
                         (append js-builtins '("string" "number" "boolean" "any" "unknown" "never")) #t #t))
  (define python
    (make-clike '("#") '() '(#\" #\') '("\"\"\"" "'''")
                '("and" "as" "assert" "async" "await" "break" "class" "continue" "def" "del" "elif"
                  "else" "except" "finally" "for" "from" "global" "if" "import" "in" "is" "lambda"
                  "nonlocal" "not" "or" "pass" "raise" "return" "try" "while" "with" "yield" "match" "case")
                '("True" "False" "None")
                '("print" "len" "range" "self" "int" "str" "float" "list" "dict" "set" "tuple" "open" "super")
                #t #t))
  (define rust
    (make-clike '("//") '(("/*" . "*/")) '(#\") '()
                '("as" "async" "await" "break" "const" "continue" "crate" "dyn" "else" "enum" "extern"
                  "fn" "for" "if" "impl" "in" "let" "loop" "match" "mod" "move" "mut" "pub" "ref"
                  "return" "self" "Self" "static" "struct" "super" "trait" "type" "unsafe" "use"
                  "where" "while")
                '("true" "false" "None" "Some" "Ok" "Err")
                '("println" "vec" "format" "String" "Vec" "Option" "Result" "Box" "i32" "i64" "u8"
                  "u32" "u64" "usize" "f64" "bool" "str")
                #t #f))
  (define go
    (make-clike '("//") '(("/*" . "*/")) '(#\" #\' #\`) '()
                '("break" "case" "chan" "const" "continue" "default" "defer" "else" "fallthrough"
                  "for" "func" "go" "goto" "if" "import" "interface" "map" "package" "range"
                  "return" "select" "struct" "switch" "type" "var")
                '("true" "false" "nil" "iota")
                '("make" "len" "cap" "append" "new" "panic" "recover" "string" "int" "error" "byte" "rune" "bool")
                #t #f))
  (define c-lang
    (make-clike '("//") '(("/*" . "*/")) '(#\" #\') '()
                '("auto" "break" "case" "const" "continue" "default" "do" "else" "enum" "extern"
                  "for" "goto" "if" "inline" "register" "return" "sizeof" "static" "struct" "switch"
                  "typedef" "union" "volatile" "while" "class" "namespace" "template" "typename"
                  "public" "private" "protected" "virtual" "override" "new" "delete" "using"
                  "#include" "#define" "#if" "#ifdef" "#ifndef" "#endif" "#else")
                '("true" "false" "NULL" "nullptr")
                '("int" "char" "float" "double" "void" "long" "short" "unsigned" "signed" "bool"
                  "size_t" "printf" "malloc" "free" "std")
                #t #f))
  (define java
    (make-clike '("//") '(("/*" . "*/")) '(#\" #\') '("\"\"\"")
                '("abstract" "break" "case" "catch" "class" "continue" "default" "do" "else" "enum"
                  "extends" "final" "finally" "for" "if" "implements" "import" "instanceof"
                  "interface" "new" "package" "private" "protected" "public" "return" "static"
                  "super" "switch" "this" "throw" "throws" "try" "var" "void" "while" "record")
                '("true" "false" "null")
                '("int" "long" "double" "float" "boolean" "char" "byte" "short" "String" "System")
                #t #t))

  ;; ------------------------------------------------------------ JSON

  (define (scan-json s)
    (let-values ([(emit! done) (make-emitter)])
      (let ([n (string-length s)])
        (let loop ([i 0])
          (when (< i n)
            (let ([c (string-ref s i)])
              (cond
                [(char=? c #\")
                 (let ([e (string-end s i #\" #f)])
                   (emit! (if (eqv? (next-non-space s e) #\:) 'p 's) (substring s i e)) (loop e))]
                [(or (char-numeric? c) (char=? c #\-))
                 (let ([e (number-end s (+ i 1))]) (emit! 'n (substring s i e)) (loop e))]
                [(char-alphabetic? c)
                 (let ([e (scan-while s i char-alphabetic?)]) (emit! 'l (substring s i e)) (loop e))]
                [(memv c '(#\{ #\} #\[ #\] #\: #\,)) (emit! 'u (string c)) (loop (+ i 1))]
                [else (emit! #f (string c)) (loop (+ i 1))]))))
        (done))))

  ;; ------------------------------------------------------------ Scheme / Lisp

  (define scheme-keywords
    '("define" "define-syntax" "define-record-type" "define-component" "define-collection"
      "lambda" "case-lambda" "let" "let*" "letrec" "letrec*" "let-values" "let*-values"
      "named-lambda" "if" "cond" "case" "when" "unless" "else" "and" "or" "not" "begin" "do"
      "set!" "quote" "quasiquote" "unquote" "unquote-splicing" "syntax-rules" "syntax-case"
      "with-syntax" "guard" "parameterize" "import" "export" "library" "module" "require"
      "provide" "delay" "force" "values" "call-with-values" "dynamic-wind" "fluid-let" "defn" "fn"
      "defmacro" "defun" "setq" "progn" "=>"))

  (define (scheme-delim? c) (or (char-whitespace? c) (memv c '(#\( #\) #\[ #\] #\" #\; #\' #\` #\,))))

  (define (scan-scheme s)
    (let-values ([(emit! done) (make-emitter)])
      (let ([n (string-length s)])
        (let loop ([i 0])
          (when (< i n)
            (let ([c (string-ref s i)])
              (cond
                [(char=? c #\;) (let ([e (line-end s i)]) (emit! 'c (substring s i e)) (loop e))]
                [(at? s i "#|")
                 (let* ([e0 (string-contains s "|#" (+ i 2))] [e (if e0 (+ e0 2) n)])
                   (emit! 'c (substring s i e)) (loop e))]
                [(char=? c #\") (let ([e (string-end s i #\" #t)]) (emit! 's (substring s i e)) (loop e))]
                [(at? s i "#\\")
                 (let ([e (if (< (+ i 3) n)
                              (let ([e (scan-while s (+ i 3) (lambda (c) (not (scheme-delim? c))))]) e)
                              (min n (+ i 3)))])
                   (emit! 's (substring s i e)) (loop e))]
                [(memv c '(#\( #\) #\[ #\])) (emit! 'u (string c)) (loop (+ i 1))]
                [(memv c '(#\' #\` #\,))
                 (let ([e (if (and (char=? c #\,) (at? s (+ i 1) "@")) (+ i 2) (+ i 1))])
                   (emit! 'o (substring s i e)) (loop e))]
                [(char-whitespace? c) (emit! #f (string c)) (loop (+ i 1))]
                [else
                 (let* ([e (scan-while s i (lambda (c) (not (scheme-delim? c))))]
                        [e (if (= e i) (+ i 1) e)]
                        [w (substring s i e)]
                        [head? (memv (prev-non-space s i) '(#\( #\[))]
                        [class (cond
                                 [(member w '("#t" "#f" "#true" "#false" "nil" "t")) 'l]
                                 [(string->number w) 'n]
                                 [(and (> (string-length w) 1) (or (string-prefix? "#:" w) (string-prefix? ":" w)
                                                                   (string-suffix? ":" w)))
                                  'l]
                                 [(string-prefix? "#" w) 'o]
                                 [(member w scheme-keywords) (if head? 'k 'k)]
                                 [head? 'f]
                                 [(and (char-upper-case? (string-ref w 0)) (> (string-length w) 1)) 't]
                                 [else #f])])
                   (emit! class w) (loop e))]))))
        (done))))

  ;; ------------------------------------------------------------ HTML / XML

  (define (scan-html s)
    (let-values ([(emit! done) (make-emitter)])
      (let ([n (string-length s)])
        (let loop ([i 0])
          (when (< i n)
            (let ([c (string-ref s i)])
              (cond
                [(at? s i "<!--")
                 (let* ([e0 (string-contains s "-->" (+ i 4))] [e (if e0 (+ e0 3) n)])
                   (emit! 'c (substring s i e)) (loop e))]
                [(and (char=? c #\<) (< (+ i 1) n)
                      (or (char-alphabetic? (string-ref s (+ i 1))) (memv (string-ref s (+ i 1)) '(#\/ #\! #\?))))
                 (let* ([open-end (if (memv (string-ref s (+ i 1)) '(#\/ #\! #\?)) (+ i 2) (+ i 1))]
                        [name-end (scan-while s open-end (lambda (c) (or (ident-char? c) (memv c '(#\- #\: #\.)))))])
                   (emit! 'u (substring s i open-end))
                   (emit! 'g (substring s open-end name-end))
                   ;; attributes until > or />
                   (let attrs ([j name-end])
                     (cond
                       [(>= j n) (loop j)]
                       [(at? s j "/>") (emit! 'u "/>") (loop (+ j 2))]
                       [(memv (string-ref s j) '(#\> #\?))
                        (let ([e (if (and (char=? (string-ref s j) #\?) (at? s (+ j 1) ">")) (+ j 2) (+ j 1))])
                          (emit! 'u (substring s j e)) (loop e))]
                       [(memv (string-ref s j) '(#\" #\'))
                        (let ([e (string-end s j (string-ref s j) #t)]) (emit! 's (substring s j e)) (attrs e))]
                       [(char=? (string-ref s j) #\=) (emit! 'o "=") (attrs (+ j 1))]
                       [(char-whitespace? (string-ref s j)) (emit! #f (string (string-ref s j))) (attrs (+ j 1))]
                       [else
                        (let ([e (scan-while s j (lambda (c) (not (or (char-whitespace? c) (memv c '(#\= #\> #\/ #\" #\')))))) ])
                          (let ([e (if (= e j) (+ j 1) e)])
                            (emit! 'a (substring s j e)) (attrs e)))])))]
                [(and (char=? c #\&) (let ([e (string-index-from s #\; i)]) (and e (< (- e i) 12) e)))
                 => (lambda (e) (emit! 'l (substring s i (+ e 1))) (loop (+ e 1)))]
                [else (emit! #f (string c)) (loop (+ i 1))]))))
        (done))))

  ;; ------------------------------------------------------------ CSS

  (define (scan-css s)
    (let-values ([(emit! done) (make-emitter)])
      (let ([n (string-length s)])
        ;; declaration? = inside a block, before a `{` (else it is a selector)
        (define (declaration-ahead? i)
          (let loop ([j i])
            (cond [(>= j n) #t]
                  [(char=? (string-ref s j) #\{) #f]
                  [(memv (string-ref s j) '(#\; #\})) #t]
                  [else (loop (+ j 1))])))
        (let loop ([i 0] [depth 0] [in-value? #f])
          (when (< i n)
            (let ([c (string-ref s i)])
              (cond
                [(at? s i "/*")
                 (let* ([e0 (string-contains s "*/" (+ i 2))] [e (if e0 (+ e0 2) n)])
                   (emit! 'c (substring s i e)) (loop e depth in-value?))]
                [(memv c '(#\" #\')) (let ([e (string-end s i c #f)]) (emit! 's (substring s i e)) (loop e depth in-value?))]
                [(char=? c #\@)
                 ;; at-rule name, then its prelude up to { or ;
                 (let* ([e (scan-while s (+ i 1) (lambda (c) (or (ident-char? c) (char=? c #\-))))]
                        [stop (let find ([j e]) (cond [(>= j n) n] [(memv (string-ref s j) '(#\{ #\;)) j] [else (find (+ j 1))]))])
                   (emit! 'k (substring s i e))
                   (let prelude ([j e])
                     (if (>= j stop)
                         (loop stop depth #f)
                         (let ([c (string-ref s j)])
                           (cond
                             [(memv c '(#\" #\')) (let ([k (min stop (string-end s j c #f))]) (emit! 's (substring s j k)) (prelude k))]
                             [(char-numeric? c)
                              (let ([k (scan-while s j (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\. #\%)))))])
                                (emit! 'n (substring s j k)) (prelude k))]
                             [(or (ident-start? c) (char=? c #\-))
                              (let* ([k (scan-while s j (lambda (c) (or (ident-char? c) (char=? c #\-))))] [k (if (= k j) (+ j 1) k)]
                                     [w (substring s j k)])
                                (emit! (if (member w '("and" "or" "not" "only" "screen" "print" "all")) 'k 'p) w) (prelude k))]
                             [(memv c '(#\( #\) #\: #\,)) (emit! 'u (string c)) (prelude (+ j 1))]
                             [else (emit! #f (string c)) (prelude (+ j 1))])))))]
                [(char=? c #\{) (emit! 'u "{") (loop (+ i 1) (+ depth 1) #f)]
                [(char=? c #\}) (emit! 'u "}") (loop (+ i 1) (max 0 (- depth 1)) #f)]
                [(char=? c #\;) (emit! 'u ";") (loop (+ i 1) depth #f)]
                [(and (char=? c #\:) (> depth 0) (not in-value?) (declaration-ahead? i))
                 (emit! 'u ":") (loop (+ i 1) depth #t)]
                [in-value?
                 (cond
                   [(or (char-numeric? c) (and (memv c '(#\. #\-)) (< (+ i 1) n) (char-numeric? (string-ref s (+ i 1)))))
                    (let ([e (scan-while s (+ i 1) (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\. #\%)))))])
                      (emit! 'n (substring s i e)) (loop e depth #t))]
                   [(and (char=? c #\#) (< (+ i 1) n) (char-alphabetic? (string-ref s (+ i 1))) )
                    (let ([e (scan-while s (+ i 1) ident-char?)]) (emit! 'n (substring s i e)) (loop e depth #t))]
                   [(char=? c #\#)
                    (let ([e (scan-while s (+ i 1) ident-char?)]) (emit! 'n (substring s i e)) (loop e depth #t))]
                   [(at? s i "!important") (emit! 'k "!important") (loop (+ i 10) depth #t)]
                   [(or (ident-start? c) (char=? c #\-))
                    (let* ([e (scan-while s i (lambda (c) (or (ident-char? c) (char=? c #\-))))]
                           [e (if (= e i) (+ i 1) e)])
                      (emit! (if (eqv? (and (< e n) (string-ref s e)) #\() 'f 'l) (substring s i e)) (loop e depth #t))]
                   [(memv c '(#\( #\) #\,)) (emit! 'u (string c)) (loop (+ i 1) depth #t)]
                   [else (emit! #f (string c)) (loop (+ i 1) depth #t)])]
                [(and (> depth 0) (or (ident-start? c) (char=? c #\-)) (declaration-ahead? i))
                 (let ([e (scan-while s i (lambda (c) (or (ident-char? c) (char=? c #\-))))])
                   (emit! 'p (substring s i e)) (loop e depth #f))]
                ;; selectors
                [(memv c '(#\. #\#))
                 (let ([e (scan-while s (+ i 1) (lambda (c) (or (ident-char? c) (char=? c #\-))))])
                   (emit! 'a (substring s i e)) (loop e depth #f))]
                [(char=? c #\:)
                 (let ([e (scan-while s (+ i 1) (lambda (c) (or (ident-char? c) (memv c '(#\- #\:)))))])
                   (emit! 'k (substring s i e)) (loop e depth #f))]
                [(ident-start? c)
                 (let ([e (scan-while s i (lambda (c) (or (ident-char? c) (char=? c #\-))))])
                   (emit! 'g (substring s i e)) (loop e depth #f))]
                [(memv c '(#\> #\+ #\~ #\, #\* #\( #\) #\[ #\])) (emit! 'o (string c)) (loop (+ i 1) depth #f)]
                [else (emit! #f (string c)) (loop (+ i 1) depth in-value?)]))))
        (done))))

  ;; ------------------------------------------------------------ shell

  (define shell-keywords
    '("if" "then" "else" "elif" "fi" "for" "in" "do" "done" "while" "until" "case" "esac"
      "function" "return" "export" "local" "readonly" "set" "unset" "source" "exit" "select"))

  (define (scan-shell s)
    (let-values ([(emit! done) (make-emitter)])
      (let ([n (string-length s)])
        (let loop ([i 0] [command-pos? #t])
          (when (< i n)
            (let ([c (string-ref s i)])
              (cond
                [(and (char=? c #\#) (or (= i 0) (char-whitespace? (string-ref s (- i 1)))))
                 (let ([e (line-end s i)]) (emit! 'c (substring s i e)) (loop e #f))]
                [(char=? c #\newline) (emit! #f "\n") (loop (+ i 1) #t)]
                [(memv c '(#\" #\'))
                 (let ([e (string-end s i c #t)]) (emit! 's (substring s i e)) (loop e #f))]
                [(and (char=? c #\$) (< (+ i 1) n))
                 (let ([e (cond
                            [(char=? (string-ref s (+ i 1)) #\{)
                             (let ([k (string-index-from s #\} i)]) (if k (+ k 1) n))]
                            [(char=? (string-ref s (+ i 1)) #\() (+ i 2)]
                            [else (max (+ i 2) (scan-while s (+ i 1) ident-char?))])])
                   (emit! 'v (substring s i e))
                   (loop e (char=? (string-ref s (+ i 1)) #\()))]
                [(memv c '(#\| #\; #\&)) (emit! 'o (string c)) (loop (+ i 1) #t)]
                [(memv c '(#\> #\<)) (emit! 'o (string c)) (loop (+ i 1) #f)]
                [(memv c '(#\space #\tab)) (emit! #f (string c)) (loop (+ i 1) command-pos?)]
                [(and (char=? c #\\) (< (+ i 1) n)) (emit! #f (substring s i (+ i 2))) (loop (+ i 2) command-pos?)]
                [else
                 (let* ([e (scan-while s i (lambda (c) (not (or (char-whitespace? c) (memv c '(#\| #\; #\& #\> #\< #\" #\' #\$ #\( #\)))))))]
                        [e (if (= e i) (+ i 1) e)]
                        [w (substring s i e)]
                        [class (cond
                                 [(member w shell-keywords) 'k]
                                 [(string-index w #\=) 'v]
                                 [(and command-pos? (not (member w '("(" ")")))) 'f]
                                 [(string-prefix? "-" w) 'a]
                                 [(string->number w) 'n]
                                 [else #f])])
                   (emit! class w)
                   (loop e (and (member w shell-keywords) #t)))]))))
        (done))))

  ;; ------------------------------------------------------------ YAML, diff

  (define (scan-yaml s)
    (let-values ([(emit! done) (make-emitter)])
      (for-each
        (lambda (line k)
          (when (> k 0) (emit! #f "\n"))
          (let* ([t (string-trim-left line)]
                 [indent (substring line 0 (- (string-length line) (string-length t)))])
            (emit! #f indent)
            (cond
              [(string-prefix? "#" t) (emit! 'c t)]
              [(member (string-trim t) '("---" "...")) (emit! 'u t)]
              [else
               (let* ([dash? (string-prefix? "- " t)]
                      [t (if dash? (begin (emit! 'u "- ") (substring t 2 (string-length t))) t)]
                      [colon (let ([i (string-contains t ": ")])
                               (or i (and (string-suffix? ":" t) (- (string-length t) 1))))])
                 (if (and colon (not (memv (string-ref t 0) '(#\" #\'))))
                     (begin (emit! 'p (substring t 0 colon))
                            (emit! 'u ":")
                            (yaml-value (substring t (+ colon 1) (string-length t)) emit!))
                     (yaml-value t emit!)))])))
        (string-split s #\newline)
        (iota (length (string-split s #\newline))))
      (done)))

  ;; Emits exactly v: leading space, the value (class from its trimmed
  ;; text), then any trailing " # comment".
  (define (yaml-value v emit!)
    (let* ([body (string-trim-left v)]
           [lead (substring v 0 (- (string-length v) (string-length body)))]
           ;; chezstro-xm6: a # inside a quoted value is not a comment
           [cmt (let* ([q (and (> (string-length body) 0) (memv (string-ref body 0) '(#\" #\')) (string-ref body 0))]
                       [qend (and q (string-index-from body q 1))]
                       [from (if qend (+ qend 1) 0)]
                       [c (string-contains (substring body from (string-length body)) " #")])
                  (and c (+ c from)))]
           [val (if cmt (substring body 0 cmt) body)]
           [rest (if cmt (substring body cmt (string-length body)) "")]
           [core (string-trim val)])
      (emit! #f lead)
      (emit! (cond [(string=? core "") #f]
                   [(memv (string-ref core 0) '(#\" #\')) 's]
                   [(member core '("true" "false" "null" "~" "yes" "no")) 'l]
                   [(string->number core) 'n]
                   [(memv (string-ref core 0) '(#\| #\> #\[ #\{)) 'u]
                   [else 's])
             val)
      (emit! 'c rest)))

  (define (scan-diff s)
    (let-values ([(emit! done) (make-emitter)])
      (let ([lines (string-split s #\newline)])
        (for-each (lambda (line k)
                    (when (> k 0) (emit! #f "\n"))
                    (emit! (cond [(or (string-prefix? "+++" line) (string-prefix? "---" line)) 'k]
                                 [(string-prefix? "@@" line) 'f]
                                 [(string-prefix? "+" line) 'i]
                                 [(string-prefix? "-" line) 'd]
                                 [else #f])
                           line))
                  lines (iota (length lines))))
      (done)))

  ;; ============================================================ dispatch

  (define languages
    `((("scheme" "scm" "ss" "sls" "sld" "racket" "rkt" "lisp" "elisp" "clojure" "clj" "chez") . ,scan-scheme)
      (("js" "javascript" "mjs" "cjs" "jsx") . ,(lambda (s) (scan-clike s js)))
      (("ts" "typescript" "tsx" "mts") . ,(lambda (s) (scan-clike s ts)))
      (("json" "jsonc" "json5") . ,scan-json)
      (("css" "scss" "less") . ,scan-css)
      (("html" "htm" "xml" "svg" "xhtml" "vue" "astro") . ,scan-html)
      (("sh" "bash" "zsh" "shell" "console" "fish" "just" "justfile" "make" "makefile") . ,scan-shell)
      (("py" "python") . ,(lambda (s) (scan-clike s python)))
      (("rs" "rust") . ,(lambda (s) (scan-clike s rust)))
      (("go" "golang") . ,(lambda (s) (scan-clike s go)))
      (("c" "h" "cpp" "c++" "cc" "hpp" "cxx") . ,(lambda (s) (scan-clike s c-lang)))
      (("java" "kotlin" "kt" "scala" "cs" "csharp" "swift") . ,(lambda (s) (scan-clike s java)))
      (("yaml" "yml" "toml") . ,scan-yaml)
      (("diff" "patch") . ,scan-diff)))

  (define (lookup-scanner lang)
    (and lang
         (let ([l (string-downcase lang)])
           (let loop ([ls languages])
             (cond [(null? ls) #f]
                   [(member l (caar ls)) (cdar ls)]
                   [else (loop (cdr ls))])))))

  (define (known-language? lang) (and (lookup-scanner lang) #t))

  ;; -> list of (class . text); class #f is plain text.
  (define (highlight-code code lang)
    (let ([scan (lookup-scanner lang)])
      (if scan
          (guard (c [#t (list (cons #f code))])   ; never fail a build over colors
            (scan code))
          (list (cons #f code)))))

  ;; ============================================================ blocks

  ;; "js {1,3-4} title=\"a.js\"" -> (values lang line-set title)
  (define (parse-fence-info info)
    (let* ([info (string-trim (or info ""))]
           [sp (let loop ([i 0]) (cond [(>= i (string-length info)) #f]
                                       [(char-whitespace? (string-ref info i)) i]
                                       [else (loop (+ i 1))]))]
           [lang (let ([l (if sp (substring info 0 sp) info)])
                   (and (not (string=? l "")) (not (string-prefix? "{" l)) (not (string-index l #\=)) l))]
           [rest (if lang (if sp (substring info sp (string-length info)) "") info)]
           [marks (let ([o (string-index rest #\{)])
                    (if o
                        (let ([c (string-index-from rest #\} o)])
                          (if c (parse-ranges (substring rest (+ o 1) c)) '()))
                        '()))]
           [title (let ([t (string-contains rest "title=")])
                    (and t (let* ([s (+ t 6)])
                             (and (< s (string-length rest))
                                  (let ([q (string-ref rest s)])
                                    (if (memv q '(#\" #\'))
                                        (let ([e (string-index-from rest q (+ s 1))])
                                          (and e (substring rest (+ s 1) e)))
                                        (let ([e (let loop ([i s]) (if (and (< i (string-length rest)) (not (char-whitespace? (string-ref rest i)))) (loop (+ i 1)) i))])
                                          (substring rest s e))))))))])
      (values lang marks title)))

  (define (parse-ranges s)
    (apply append
           (map (lambda (part)
                  (let* ([part (string-trim part)] [dash (string-index part #\-)])
                    (if dash
                        (let ([a (string->number (substring part 0 dash))]
                              [b (string->number (substring part (+ dash 1) (string-length part)))])
                          (if (and a b (<= a b) (< (- b a) 10000)) (map (lambda (k) (+ a k)) (iota (+ 1 (- b a)))) '()))
                        (let ([a (string->number part)]) (if a (list a) '())))))
                (string-split s #\,))))

  ;; Split tokens into lines: list of lists of (class . text).
  (define (tokens->lines tokens)
    (let loop ([ts tokens] [line '()] [lines '()])
      (if (null? ts)
          (reverse (cons (reverse line) lines))
          (let* ([class (caar ts)] [parts (string-split (cdar ts) #\newline)])
            (let inner ([parts parts] [line line] [lines lines] [first? #t])
              (cond
                [(null? parts) (loop (cdr ts) line lines)]
                [else
                 (let ([line (if (string=? (car parts) "") line (cons (cons class (car parts)) line))])
                   (if (null? (cdr parts))
                       (inner '() line lines #f)
                       (inner (cdr parts) '() (cons (reverse line) lines) #f)))]))))))

  (define (token->sxml t)
    (if (car t) `(span (@ (class ,(symbol->string (car t)))) ,(cdr t)) (cdr t)))

  ;; SXML for a fenced code block.
  (define (code-block code info)
    (let-values ([(lang marks title) (parse-fence-info info)])
      (let* ([code (if (string-suffix? "\n" code) (substring code 0 (- (string-length code) 1)) code)]
             [tokens (if (highlighting?) (highlight-code code lang) (list (cons #f code)))]
             [lines (tokens->lines tokens)]
             [body (let loop ([ls lines] [k 1] [acc '()])
                     (if (null? ls)
                         (reverse acc)
                         (loop (cdr ls) (+ k 1)
                               (cons `(span (@ (class ,(if (memv k marks) "line hl" "line")))
                                        ,@(map token->sxml (car ls)))
                                     (if (null? acc) acc (cons "\n" acc))))))]
             [pre `(pre (@ (class "chz-code") ,@(if lang `((data-language ,lang)) '()))
                     (code ,@(if lang `((@ (class ,(string-append "language-" lang)))) '()) ,@body))])
        (if title
            `(figure (@ (class "chz-code-figure")) (figcaption ,title) ,pre)
            pre))))

  ;; ============================================================ themes

  (define (palette bg fg muted c s n k f v b l t a g p u o i d hl)
    (format ".chz-code{background:~a;color:~a;padding:1rem 1.1rem;border-radius:8px;overflow-x:auto;line-height:1.55;tab-size:2}
.chz-code code{background:none;padding:0;color:inherit;font-size:inherit}
.chz-code .line{display:inline-block;min-width:100%}
.chz-code .hl{background:~a;box-shadow:-1.1rem 0 0 ~a,1.1rem 0 0 ~a}
.chz-code .c{color:~a;font-style:italic}.chz-code .s{color:~a}.chz-code .n{color:~a}.chz-code .k{color:~a}
.chz-code .f{color:~a}.chz-code .v{color:~a}.chz-code .b{color:~a}.chz-code .l{color:~a}.chz-code .t{color:~a}
.chz-code .a{color:~a}.chz-code .g{color:~a}.chz-code .p{color:~a}.chz-code .u{color:~a}.chz-code .o{color:~a}
.chz-code .i{color:~a}.chz-code .d{color:~a}
.chz-code-figure{margin:1.5rem 0}.chz-code-figure figcaption{font:0.8rem ui-monospace,Menlo,monospace;color:~a;padding:0.3rem 0.2rem}
.chz-code-figure .chz-code{margin-top:0}"
            bg fg hl hl hl c s n k f v b l t a g p u o i d muted))

  ;; Built-in themes: "ember" (dark, warm), "paper" (light) and "auto"
  ;; (paper, ember when the OS prefers dark). #f or "none": no CSS.
  (define (theme-css name)
    (let ([ember (palette "#1d1a16" "#f1e7d6" "#8c7f6d"
                          "#8c7f6d" "#b8cf7e" "#f4a259" "#ef8a62" "#f6c177" "#e9b872" "#89b4c9" "#e5a0c6"
                          "#d7c290" "#f6c177" "#ef8a62" "#c9b48f" "#a89c88" "#d1897a" "#b8cf7e" "#ef6f62" "#2f2922")]
          [paper (palette "#f6f1e7" "#2b2520" "#8a7e70"
                          "#9a8f80" "#4d7a2a" "#b05a12" "#a6371c" "#7a4e0e" "#8a5a00" "#2f6f8f" "#9b3d76"
                          "#6b5a1a" "#7a4e0e" "#a6371c" "#7d5f2d" "#8a7e70" "#8f4a3e" "#2f7a2a" "#b33a2a" "#ece2cf")])
      (cond
        [(or (not name) (member name '("none" none))) #f]
        [(member name '("paper" paper)) paper]
        [(member name '("auto" auto))
         (string-append paper "\n@media (prefers-color-scheme: dark){" ember "}")]
        [else ember])))
  )
