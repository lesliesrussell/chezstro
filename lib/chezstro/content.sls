#!chezscheme
;; chezstro-jvb
;; Content collections: src/content/<collection>/**/*.md (frontmatter + body)
;; and *.ss data entries (a single alist datum). Optional schemas live in
;; src/content/config.ss:
;;
;;   (define-collection blog
;;     (title string)              ; required
;;     (date date)                 ; required, "YYYY-MM-DD"
;;     (draft boolean #f)          ; optional with default
;;     (tags (list string) '()))
;;
;; Types: string number integer boolean date symbol any list (list T),
;; (reference c).
;;
;; chezstro-pfu.6: a collection may instead be fed by a loader, and fields
;; may refer to entries of other collections:
;;
;;   (define-collection posts
;;     (loader (glob "data/posts/**/*.{md,mdx}"))   ; paths from the project root
;;     (author (reference authors)))
;;   (define-collection authors (loader (file "data/authors.json")))
;;   (define-collection releases
;;     (loader (lambda () (fetch-json "https://example.com/releases.json")) (max-age . 3600)))
(library (chezstro content)
  (export define-collection register-collection! reset-content!
          glob file register-loader! fetch-text fetch-json loader-watch-paths loader-walk loader-files   ; chezstro-pfu.6, chezstro-pfu.8
          reference? reference-collection reference-id get-entries
          get-collection get-entry
          call-with-markdown-mode markdoc-file?  ; chezstro-2tg.6
          entry? entry-collection entry-id entry-slug entry-data entry-body entry-file
          entry-ref render-entry entry-headings
          entry-draft?  ; chezstro-gl3
          live-loader get-live-collection get-live-entry)  ; chezstro-ui2.11
  (import (chezscheme) (chezstro util) (chezstro context) (chezstro frontmatter) (chezstro markdown)
          (chezstro json)   ; chezstro-pfu.6
          (only (chezstro request) current-request))   ; chezstro-ui2.11

  (define-record-type entry
    (fields collection id slug data body file (mutable rendered)))

  (define schemas (make-hashtable string-hash string=?))
  (define cache (make-hashtable string-hash string=?))
  (define cache-lock (make-mutex))   ; chezstro-pfu.7.1: pages read it from many threads

  (define (reset-content!)
    (hashtable-clear! schemas)
    (hashtable-clear! loaders)   ; chezstro-pfu.6
    (with-mutex cache-lock (hashtable-clear! cache)))

  ;; spec: list of (field type has-default? default)
  (define (register-collection! name spec)
    (hashtable-set! schemas (if (symbol? name) (symbol->string name) name) spec))

  (define-syntax define-collection
    (lambda (x)
      (define (loader-clause? f)   ; chezstro-pfu.6: (loader expr option ...)
        (syntax-case f () [(head e . opts) (and (identifier? #'head) (eq? (syntax->datum #'head) 'loader))] [_ #f]))
      (define (field-spec f)
        (syntax-case f ()
          [(name type) #'(list 'name 'type #f #f)]
          [(name type default) #'(list 'name 'type #t default)]))
      (syntax-case x ()
        [(_ name field ...)
         (let ([clauses #'(field ...)])
           (with-syntax ([(spec ...) (map field-spec (filter (lambda (f) (not (loader-clause? f))) clauses))]
                         [(load ...) (map (lambda (f) (syntax-case f () [(_ e . opts) #'(register-loader! 'name e 'opts)]))
                                          (filter loader-clause? clauses))])
             (when (> (length #'(load ...)) 1) (syntax-violation 'define-collection "more than one loader" x))
             #'(begin (register-collection! 'name (list spec ...)) load ...)))])))

  ;; "YYYY-MM-DD", optionally followed by a time ("T..." or " ...").
  (define (date-string? v)
    (and (string? v) (>= (string-length v) 10)
         (for-all (lambda (i) (char-numeric? (string-ref v i))) '(0 1 2 3 5 6 8 9))
         (char=? (string-ref v 4) #\-) (char=? (string-ref v 7) #\-)
         (or (= (string-length v) 10) (memv (string-ref v 10) '(#\T #\space)))
         (let ([y (string->number (substring v 0 4))]
               [m (string->number (substring v 5 7))]
               [d (string->number (substring v 8 10))])
           (and (<= 1 m 12) (<= 1 d (days-in-month y m))))))

  (define (days-in-month y m)
    (case m
      [(2) (if (and (= 0 (mod y 4)) (or (not (= 0 (mod y 100))) (= 0 (mod y 400)))) 29 28)]
      [(4 6 9 11) 30]
      [else 31]))

  (define (type-ok? type v)
    (cond
      [(eq? type 'any) #t]
      [(eq? type 'string) (string? v)]
      [(eq? type 'number) (number? v)]
      [(eq? type 'integer) (and (integer? v) (exact? v))]
      [(eq? type 'boolean) (boolean? v)]
      [(eq? type 'date) (date-string? v)]
      [(eq? type 'symbol) (or (symbol? v) (string? v))]
      [(eq? type 'list) (list? v)]
      ;; chezstro-pfu.6: an id or slug in the named collection
      [(and (pair? type) (eq? (car type) 'reference)) (or (string? v) (symbol? v) (and (integer? v) (exact? v)) (reference? v))]
      [(and (pair? type) (eq? (car type) 'list))
       (and (list? v) (for-all (lambda (x) (type-ok? (cadr type) x)) v))]
      [else (error 'define-collection "unknown field type" type)]))

  (define (validate collection file data)
    (let ([spec (hashtable-ref schemas collection #f)])
      (if (not spec)
          data
          (let loop ([spec spec] [data data])
            (if (null? spec)
                data
                (let* ([f (car spec)] [field (car f)] [type (cadr f)]
                       [present (assq field data)])
                  (cond
                    [(and (not present) (caddr f))
                     ;; chezstro-pfu.6: defaults aren't type-checked ((image string #f) is
                     ;; fine), but a reference default is converted like a given value
                     (let ([d (cadddr f)] [ref? (or (and (pair? type) (eq? (car type) 'reference))
                                                    (and (pair? type) (eq? (car type) 'list) (pair? (cadr type))
                                                         (eq? (car (cadr type)) 'reference)))])
                       (loop (if (and ref? d (type-ok? type d)) spec (cdr spec))
                             (append data (list (cons field d)))))]
                    [(not present)
                     (error 'content (format "~a: missing required field `~a` (collection ~a)" file field collection))]
                    [(not (type-ok? type (cdr present)))
                     (error 'content (format "~a: field `~a` should be ~s, got ~s" file field type (cdr present)))]
                    ;; chezstro-pfu.6: references become records, checked once loaded
                    [(and (pair? type) (or (eq? (car type) 'reference)
                                           (and (eq? (car type) 'list) (pair? (cadr type)) (eq? (car (cadr type)) 'reference)))
                          (not (reference? (cdr present)))
                          (not (and (list? (cdr present)) (for-all reference? (cdr present)))))
                     (let* ([target (symbol->string (cadr (if (eq? (car type) 'list) (cadr type) type)))]
                            [mk (lambda (v) (if (reference? v) v (make-reference target (id-string v))))]
                            [v (if (eq? (car type) 'list) (map mk (cdr present)) (mk (cdr present)))])
                       (loop (cdr spec) (map (lambda (p) (if (eq? (car p) field) (cons field v) p)) data)))]
                    [(and (eq? type 'symbol) (string? (cdr present)))
                     (loop (cdr spec) (map (lambda (p) (if (eq? (car p) field) (cons field (string->symbol (cdr p))) p)) data))]
                    [else (loop (cdr spec) data)])))))))

;; chezstro-2tg.6
  (define (markdoc-file? f) (and (string? f) (string-suffix? ".mdoc" f)))
  ;; Runs thunk with the markdown flavour of file (.mdx, .mdoc or plain),
  ;; Markdoc's tags and variables from (markdoc (tags ...) (variables ...)).
  (define (call-with-markdown-mode file fm thunk)
    (let ([cfg (let ([c (config-ref 'markdoc '())]) (if (list? c) c '()))])
      (define (table key)
        (let ([t (alist-ref cfg key '())])
          (unless (and (list? t) (for-all (lambda (e) (and (pair? e) (symbol? (car e)))) t))
            (error 'config (format "(markdoc (~a ...)) takes (name . value) pairs: ~s" key t)))
          t))
      (parameterize ([mdx-enabled? (and (string? file) (string-suffix? ".mdx" file))]
                     [markdoc-enabled? (markdoc-file? file)]
                     [markdoc-file (and (string? file) file)]   ; chezstro-ui2.13
                     [markdoc-root (current-root)]   ; chezstro-ui2.13
                     [markdoc-tags (if (markdoc-file? file)
                                       (map (lambda (e) (if (symbol? (cdr e)) e
                                                            (error 'config (format "(markdoc (tags (~a . ~s))): a tag maps to a component name" (car e) (cdr e)))))
                                            (table 'tags))
                                       '())]
                     [markdoc-variables (if (markdoc-file? file) (table 'variables) '())]
                     [markdown-frontmatter fm])
        (thunk))))

  (define (strip-ext rel)
    (cond [(string-suffix? ".md" rel) (substring rel 0 (- (string-length rel) 3))]
          [(string-suffix? ".mdoc" rel) (substring rel 0 (- (string-length rel) 5))]  ; chezstro-2tg.6
          [(string-suffix? ".mdx" rel) (substring rel 0 (- (string-length rel) 4))]  ; chezstro-kzs
          [(string-suffix? ".ss" rel) (substring rel 0 (- (string-length rel) 3))]
          [else #f]))

  (define (load-entry collection dir rel)
    (let* ([file (path-join dir rel)]
           [id (strip-ext rel)])
      (and id
           (not (exists (lambda (s) (string-prefix? "_" s)) (path-split-segments rel)))
           (let-values ([(data body)
                         (if (or (string-suffix? ".md" rel) (string-suffix? ".mdx" rel) (markdoc-file? rel))   ; chezstro-2tg.6
                             (split-frontmatter (read-file-string file))
                             (values (call-with-input-file file read) ""))])
             (let* ([data (validate collection file (if (list? data) data '()))]
                    [slug (let ([s (alist-ref data 'slug)]) (if (string? s) s id))])
               (make-entry collection id slug data body file #f))))))

  ;; ------------------------------------------------------------ chezstro-pfu.6: loaders

  (define-record-type reference (fields collection id))
  (define reference-writer-set   ; a definition: the library body continues with definitions
    (record-writer (record-type-descriptor reference)
    (lambda (r p wr) (display "#<reference " p) (display (reference-collection r) p) (display "/" p) (display (reference-id r) p) (display ">" p))))

  (define loaders (make-hashtable string-hash string=?))
  (define-record-type glob-loader (fields pattern))
  (define-record-type file-loader (fields path))

  ;; (glob "data/posts/**/*.md"): files under the project root; an entry's id
  ;; is its path below the pattern's fixed directories, without extension
  (define (glob pattern)
    (unless (string? pattern) (error 'glob "expected a pattern string" pattern))
    (make-glob-loader pattern))
  ;; (file "data/authors.json"): one file holding every entry
  (define (file path)
    (unless (string? path) (error 'file "expected a path string" path))
    (make-file-loader path))

  ;; Directories and files the loaders read, for `chezstro dev` to watch
  ;; (relative to the project root).
  (define (loader-watch-paths)
    (filter string?
      (map (lambda (l)
             (let ([l (car l)])
               (cond [(glob-loader? l) (let-values ([(base pats) (split-glob (glob-loader-pattern l))]) base)]
                     [(file-loader? l) (file-loader-path l)]
                     [else #f])))
           (vector->list (hashtable-values loaders)))))

;; chezstro-pfu.8
  ;; Every file the glob and file loaders read, relative to the project
  ;; root ("a/b", never "/a", "./a" or ".."). Raises for a path outside the
  ;; project or one that doesn't exist.
  (define (loader-files)
    (define (norm rel)
      (let ([segs (filter (lambda (s) (not (member s '("" ".")))) (path-split-segments rel))])
        (when (member ".." segs) (error 'loader (format "~a is outside the project" rel)))
        (if (null? segs) "" (apply path-join segs))))
    (apply append
      (map (lambda (l)
             (let ([l (car l)])
               (cond
                 [(glob-loader? l)
                  (let-values ([(base pats) (split-glob (glob-loader-pattern l))])
                    (let* ([base (norm base)] [dir (path-join (current-root) base)])
                      (unless (file-directory? dir) (error 'loader (format "no directory ~a for ~s" base (glob-loader-pattern l))))
                      (map (lambda (rel) (if (string=? base "") rel (path-join base rel)))
                           (filter (lambda (rel) (let ([segs (path-split-segments rel)])
                                                   (and (glob-match? pats segs)
                                                        (not (exists (lambda (s) (string-prefix? "_" s)) segs)))))
                                   (loader-walk dir)))))]
                 [(file-loader? l)
                  (let ([f (norm (file-loader-path l))])
                    (unless (file-regular? (path-join (current-root) f)) (error 'loader (format "no file ~a" f)))
                    (list f))]
                 [else '()])))
           (vector->list (hashtable-values loaders)))))

  (define (register-loader! name loader opts)
    (when (and (live-loader? loader) (pair? opts))   ; chezstro-ui2.11
      (error 'define-collection (format "collection ~a: a live loader takes no options, got ~s" name opts)))
    (set! loader-out-dir (path-join (current-root) (let ([o (config-ref 'out-dir "dist")]) (if (string? o) o "dist"))))
    (unless (or (glob-loader? loader) (file-loader? loader) (procedure? loader) (live-loader? loader))   ; chezstro-ui2.11
      (error 'define-collection "a loader is (glob pattern), (file path), (live-loader ...) or a procedure" loader))
    (hashtable-set! loaders (if (symbol? name) (symbol->string name) name) (cons loader opts)))

  (define (check-unique-ids! name es)
    (let ([seen (make-hashtable string-hash string=?)])
      (for-each (lambda (e)
                  (when (hashtable-ref seen (entry-id e) #f)
                    (error 'content (format "collection ~a has two entries with id ~s" name (entry-id e))))
                  (hashtable-set! seen (entry-id e) #t))
                es)))

  ;; Hidden drafts aren't checked; a reference to one is reported as such.
  (define (check-references! es)
    (for-each
      (lambda (e)
        (unless (and (entry-draft? e) (not (drafts-visible?)))
          (for-each
            (lambda (p)
              (for-each (lambda (r)
                          ;; chezstro-ui2.11: a live collection's entries exist only per request
                          (when (and (reference? r) (not (live-collection? (reference-collection r))) (not (get-entry r)))
                            (error 'content (format "~a: field `~a` refers to ~a/~a, ~a"
                                                    (entry-label e) (car p) (reference-collection r) (reference-id r)
                                                    (if (any-entry r) "which is a draft" "which doesn't exist")))))
                        (if (list? (cdr p)) (cdr p) (list (cdr p)))))
            (entry-data e))))
      es))

  ;; the referenced entry even when it is a hidden draft
  (define (any-entry r)
    (let ([es (with-mutex cache-lock (hashtable-ref cache (reference-collection r) #f))])
      (and es (find (lambda (x) (or (string=? (entry-id x) (reference-id r)) (string=? (entry-slug x) (reference-id r)))) es))))

  (define (entry-label e) (or (entry-file e) (format "collection ~a, entry ~a" (entry-collection e) (entry-id e))))

  ;; Files under dir for loaders and for dev to watch: no hidden files or
  ;; directories, no node_modules, nothing in the output directory, and no
  ;; symbolic links.
  (define loader-out-dir #f)   ; the output directory, set when loaders register
  (define (loader-walk dir)
    (let-values ([(files links) (directory-walk/no-links dir)])
      (filter (lambda (rel)
                (and (not (exists (lambda (s) (or (string-prefix? "." s) (string=? s "node_modules"))) (path-split-segments rel)))
                     (not (and loader-out-dir
                               (let ([full (path-join dir rel)])
                                 (string-prefix? (string-append loader-out-dir "/") full))))))
              files)))

  (define (run-loader name loader+opts)
    (let ([loader (car loader+opts)] [opts (cdr loader+opts)])
      (cond
        [(glob-loader? loader) (glob-entries name (glob-loader-pattern loader))]
        [(file-loader? loader) (file-entries name (file-loader-path loader))]
        [else (procedure-entries name loader (alist-ref opts 'max-age 0))])))

  ;; --- glob

  ;; "data/**/*.{md,mdx}" -> (values "data" matcher-for-the-rest)
  (define (split-glob pattern)
    (let loop ([segs (path-split-segments pattern)] [fixed '()])
      (if (and (pair? segs) (pair? (cdr segs)) (not (glob-chars? (car segs))))
          (loop (cdr segs) (cons (car segs) fixed))
          (values (apply path-join "" (reverse fixed)) segs))))

  (define (glob-chars? s) (exists (lambda (c) (memv c '(#\* #\? #\{ #\[))) (string->list s)))

  ;; segment patterns: * any run, ? one char, {a,b} alternatives
  (define (segment-match? pat s)
    (let m ([p (string->list pat)] [cs (string->list s)])
      (cond
        [(null? p) (null? cs)]
        [(char=? (car p) #\*) (or (m (cdr p) cs) (and (pair? cs) (m p (cdr cs))))]
        [(char=? (car p) #\?) (and (pair? cs) (m (cdr p) (cdr cs)))]
        [(char=? (car p) #\{)
         (let* ([close (let f ([q (cdr p)] [acc '()]) (cond [(null? q) #f] [(char=? (car q) #\}) (cons (reverse acc) (cdr q))] [else (f (cdr q) (cons (car q) acc))]))])
           (if (not close)
               (and (pair? cs) (char=? (car cs) #\{) (m (cdr p) (cdr cs)))
               (exists (lambda (alt) (m (append (string->list alt) (cdr close)) cs))
                       (string-split (list->string (car close)) #\,))))]
        [else (and (pair? cs) (char=? (car p) (car cs)) (m (cdr p) (cdr cs)))])))

  (define (glob-match? pats segs)
    (cond
      [(null? pats) (null? segs)]
      [(string=? (car pats) "**") (or (glob-match? (cdr pats) segs) (and (pair? segs) (glob-match? pats (cdr segs))))]
      [else (and (pair? segs) (segment-match? (car pats) (car segs)) (glob-match? (cdr pats) (cdr segs)))]))

  (define (glob-entries name pattern)
    (let-values ([(base pats) (split-glob pattern)])
      (let ([dir (path-join (current-root) base)])
        (unless (file-directory? dir)
          (error 'glob (format "collection ~a: no directory ~a for ~s" name base pattern)))
        (filter (lambda (x) x)
                (map (lambda (rel)
                       (and (glob-match? pats (path-split-segments rel))
                            (not (exists (lambda (s) (string-prefix? "_" s)) (path-split-segments rel)))
                            (if (string-suffix? ".json" rel)
                                (json-file-entry name dir rel)
                                (or (load-entry name dir rel)
                                    (error 'glob (format "collection ~a: can't load ~a (use .md, .mdx, .mdoc, .ss or .json)" name (path-join base rel)))))))
                     (sort string<? (loader-walk dir)))))))

  (define (json-file-entry name dir rel)
    (let* ([f (path-join dir rel)]
           [data (string->json (read-file-string f))])
      (unless (and (list? data) (for-all pair? data))
        (error 'glob (format "~a must hold one JSON object" f)))
      (make-data-entry name (substring rel 0 (- (string-length rel) 5)) data f)))

  ;; an entry from data: an optional `body` field is its Markdown
  (define (make-data-entry name id data file)
    (let* ([data (validate name (or file (format "~a/~a" name id)) data)]
           [slug (let ([s (alist-ref data 'slug)]) (if (string? s) s id))]
           [body (let ([b (alist-ref data 'body)]) (if (string? b) b ""))])
      (make-entry name id slug data body file #f)))

  ;; --- file

  (define (id-string v)
    (cond [(string? v) v] [(symbol? v) (symbol->string v)] [(number? v) (number->string v)] [else #f]))

  ;; A list of records with an `id`, or a record keyed by id, as JSON or as
  ;; one Scheme datum.
  (define (records->entries name records where)
    (cond
      [(and (list? records) (for-all (lambda (r) (and (list? r) (for-all pair? r))) records)
            (or (null? records) (assq 'id (car records))))
       (map (lambda (r)
              (let ([id (id-string (alist-ref r 'id))])
                (unless id (error 'file (format "~a: an entry has no id" where)))
                (make-data-entry name id r (and (file-exists? where) where))))
            records)]
      [(and (list? records) (for-all (lambda (r) (and (pair? r) (id-string (car r)) (list? (cdr r)))) records))
       (map (lambda (r) (make-data-entry name (id-string (car r)) (cdr r) (and (file-exists? where) where))) records)]
      [else (error 'file (format "~a must hold a list of records with an id, or a record keyed by id" where))]))

  (define (file-entries name path)
    (let ([f (path-join (current-root) path)])
      (unless (file-exists? f) (error 'file (format "collection ~a: no file ~a" name path)))
      (records->entries name
                        (cond [(string-suffix? ".json" f) (string->json (read-file-string f))]
                              [(string-suffix? ".ss" f) (call-with-input-file f read)]
                              [else (error 'file (format "collection ~a: ~a should be .json or .ss" name path))])
                        f)))

  ;; --- procedures, with an optional cache in .chezstro-cache/content/

  (define (procedure-entries name proc max-age)
    (let* ([cache-file (path-join (current-root) ".chezstro-cache" "content" (string-append name ".ss"))]
           [fresh (and (number? max-age) (> max-age 0) (file-exists? cache-file)
                       (< (- (time-second (current-time)) (time-second (file-modification-time cache-file))) max-age)
                       (let ([d (guard (c [#t #f]) (call-with-input-file cache-file read))]) (and (list? d) d)))]
           [records (or fresh (proc))])
      (unless (list? records) (error 'define-collection (format "collection ~a: the loader must return a list of records" name)))
      (when (and (not fresh) (number? max-age) (> max-age 0))
        (guard (c [#t (void)])   ; data that can't be written back isn't cached
          (let ([text (with-output-to-string (lambda () (write records)))])
            (when (equal? (read (open-input-string text)) records)
              ;; written aside and renamed, so a reader never sees half a file
              (let ([tmp (string-append cache-file "." (unique-suffix) ".tmp")])
                (write-file-string tmp text)
                (rename-file tmp cache-file))))))
      (records->entries name records (format "collection ~a" name))))

;; chezstro-ui2.11
  ;; Live collections, as Astro's: loaded per request, in pages rendered on
  ;; demand, never at build time.
  ;;   (define-collection products
  ;;     (loader (live-loader (lambda (filter) (fetch-json ...))     ; -> records with an id
  ;;                          (lambda (id) (fetch-json ...))))       ; optional: one record or #f
  ;;     (title string))
  ;; The records are validated against the fields, as any loader's. Within
  ;; one request each call is made once.
  (define-record-type live-loader-rec (fields collection entry))
  (define (live-loader? x) (live-loader-rec? x))
  (define live-loader
    (case-lambda
      [(collection) (live-loader collection #f)]
      [(collection entry)
       (unless (and (procedure? collection) (logtest (procedure-arity-mask collection) 3))
         (error 'live-loader "expected a procedure of no argument or one (the filter) that loads the collection" collection))
       (unless (or (not entry) (and (procedure? entry) (logbit? 1 (procedure-arity-mask entry))))
         (error 'live-loader "expected a procedure of one argument (the id) that loads one entry, or #f" entry))
       (make-live-loader-rec collection entry)]))

  ;; request -> hashtable (name kind arg) -> result
  (define live-memo (make-ephemeron-eq-hashtable))   ; the request alone keeps its answers
  (define live-lock (make-mutex))
  (define (live-call name kind arg thunk)
    (let ([req (current-request)])
      (unless req
        (error 'live-collection
               (format "~a is a live collection, loaded per request: read it in a page rendered on demand ((define prerender #f))" name)))
      (let ([memo (with-mutex live-lock
                    (or (hashtable-ref live-memo req #f)
                        (let ([h (make-hashtable equal-hash equal?)]) (hashtable-set! live-memo req h) h)))]
            [key (list name kind arg)])
        (let ([hit (with-mutex live-lock (hashtable-ref memo key #f))])
          (if hit
              (car hit)
              (let ([v (thunk)])
                (with-mutex live-lock (hashtable-set! memo key (list v)))
                v))))))

  (define (live-collection? name)
    (let ([l (hashtable-ref loaders (if (symbol? name) (symbol->string name) name) #f)])
      (and l (live-loader? (car l)) #t)))
  (define (live-of name)
    (let* ([name (if (symbol? name) (symbol->string name) name)]
           [l (hashtable-ref loaders name #f)])
      (unless (and l (live-loader? (car l)))
        (error 'get-live-collection (format "~a isn't a live collection: give it (loader (live-loader ...)), or read it with get-collection" name)))
      (values name (car l))))

  ;; (get-live-collection 'products) or (get-live-collection 'products filter):
  ;; the loader's procedure gets the filter (#f when there's none)
  (define get-live-collection
    (case-lambda
      [(name) (get-live-collection name #f)]
      [(name what)
       (let-values ([(name l) (live-of name)])
         (live-call name 'collection what
           (lambda ()
             (let* ([proc (live-loader-rec-collection l)]
                    [records (if (logbit? 1 (procedure-arity-mask proc)) (proc what) (proc))])
               (unless (list? records)
                 (error 'get-live-collection (format "collection ~a: the live loader must return a list of records" name)))
               (let ([es (records->entries name records (format "collection ~a" name))])
                 (check-unique-ids! name es)
                 (if (drafts-visible?) es (filter (lambda (e) (not (entry-draft? e))) es)))))))]))

  ;; (get-live-entry 'products id): from the loader's entry procedure, or
  ;; else found in the whole collection. -> entry or #f
  (define (get-live-entry name key)
    (let-values ([(name l) (live-of name)])
      (let ([key (or (id-string key) (error 'get-live-entry "expected an id" key))])
        (live-call name 'entry key
          (lambda ()
            (let ([proc (live-loader-rec-entry l)])
              (if proc
                  (let ([r (proc key)])
                    (cond
                      [(not r) #f]
                      [(and (list? r) (for-all pair? r))
                       (let ([e (make-data-entry name (or (id-string (alist-ref r 'id)) key) r #f)])
                         (and (or (drafts-visible?) (not (entry-draft? e))) e))]
                      [else (error 'get-live-entry (format "collection ~a: the entry loader must return a record or #f" name))]))
                  (find (lambda (e) (or (string=? (entry-id e) key) (string=? (entry-slug e) key)))
                        (get-live-collection name)))))))))

  ;; (fetch-text url): the body of a GET, through curl. Fails on HTTP errors.
  (define (fetch-text url)
    (unless (and (string? url) (let ([u (string-downcase url)]) (or (string-prefix? "https://" u) (string-prefix? "http://" u))))
      (error 'fetch-text "expected an http(s) URL" url))
    (unless (zero? (system "command -v curl >/dev/null 2>&1"))
      (error 'fetch-text "needs curl on PATH" url))
    (let ([tmp (path-join (current-root) ".chezstro-cache" (format "fetch-~a.tmp" (unique-suffix)))])
      (mkdir-p (path-join (current-root) ".chezstro-cache"))
      (dynamic-wind
        void
        (lambda ()
          (let ([rc (system (format "curl -fsSL --max-time 30 -o ~a -- ~a 2>/dev/null"
                                    (shell-quote tmp) (shell-quote url)))])
            (unless (zero? rc) (error 'fetch-text (format "request failed (curl exit ~a: 22 is an HTTP error, 28 a timeout, 6 an unknown host)" rc) url))
            (let ([t (read-file-string tmp)]) (if (string? t) t ""))))
        (lambda () (when (file-exists? tmp) (delete-file tmp))))))

  (define (fetch-json url) (string->json (fetch-text url)))

  (define (shell-quote s) (string-append "'" (string-replace-all s "'" "'\\''") "'"))

  ;; chezstro-gl3
  ;; Entries with `draft: true` are left out of production builds and kept in
  ;; `chezstro dev`. Config (drafts . #t) always keeps them, (drafts . #f)
  ;; never does.
  (define (entry-draft? e) (eq? (alist-ref (entry-data e) 'draft #f) #t))

  (define (drafts-visible?)
    (let ([cfg (let ([c (current-config)]) (and (list? c) (assq 'drafts c)))])
      (if cfg (and (cdr cfg) #t) (current-dev?))))

  ;; chezstro-pfu.6: procedure-loader entries have no file
  (define (mdx-entry? e) (and (entry-file e) (string-suffix? ".mdx" (entry-file e)) #t))

  ;; All entries of a collection (sorted by id for directories and globs, in
  ;; file order for `file` and procedure loaders), optionally filtered.
  (define get-collection
    (case-lambda
      [(name) (get-collection name #f)]
      [(name pred)
       (let* ([name (if (symbol? name) (symbol->string name) name)]
              [_ (let ([l (hashtable-ref loaders name #f)])   ; chezstro-ui2.11
                   (when (and l (live-loader? (car l)))
                     (error 'get-collection (format "~a is a live collection: read it per request with (get-live-collection '~a)" name name))))]
              [entries
               (or (with-mutex cache-lock (hashtable-ref cache name #f))   ; chezstro-pfu.7.1
                   (let ([es (let ([loader (hashtable-ref loaders name #f)])   ; chezstro-pfu.6
                               (if loader
                                   (run-loader name loader)
                                   (let ([dir (src-path "content" name)])
                                     (unless (file-directory? dir)
                                       (error 'get-collection (format "no collection directory src/content/~a, and no loader for it" name)))
                                     (filter (lambda (x) x)
                                             (map (lambda (rel) (load-entry name dir rel)) (directory-walk dir))))))])
                     (check-unique-ids! name es)
                     (with-mutex cache-lock (hashtable-set! cache name es))
                     ;; chezstro-pfu.6: after caching, so references back here don't
                     ;; loop; a failed check takes the entries out again
                     (guard (c [#t (with-mutex cache-lock (hashtable-delete! cache name)) (raise c)])
                       (check-references! es))
                     es))])
         (let ([entries (if (drafts-visible?) entries (filter (lambda (e) (not (entry-draft? e))) entries))])  ; chezstro-gl3
           (if pred (filter pred entries) entries)))]))

  ;; Look up by id or slug, or follow a reference: (get-entry ref).
  (define get-entry
    (case-lambda
      [(ref)   ; chezstro-pfu.6
       (unless (reference? ref) (error 'get-entry "expected a reference, or a collection and an id" ref))
       (get-entry (reference-collection ref) (reference-id ref))]
      [(name key)
       (let ([key (if (symbol? key) (symbol->string key) key)])
         (if (live-collection? name)   ; chezstro-ui2.11: a reference to a live entry, per request
             (get-live-entry name key)
             (find (lambda (e) (or (string=? (entry-id e) key) (string=? (entry-slug e) key)))
                   (get-collection name))))]))

  ;; chezstro-pfu.6: the entries a list of references points at
  (define (get-entries refs) (map get-entry refs))

  (define entry-ref
    (case-lambda
      [(e key) (entry-ref e key #f)]
      [(e key default)
       (case key
         [(id) (entry-id e)]
         [(slug) (entry-slug e)]
         [(body) (entry-body e)]
         [else (alist-ref (entry-data e) key default)])]))

  ;; Rendered markdown body as a list of SXML nodes (cached).
  (define (render-entry e)
    (or (entry-rendered e)
        (let ([sx (call-with-markdown-mode (entry-file e) (entry-data e)   ; chezstro-kzs, chezstro-2tg.6
                    (lambda () (markdown->sxml (entry-body e))))])
          ;; chezstro-czf: .mdx output can depend on the page rendering it
          ;; ({,(current-url)}), so only plain markdown is cached
          (unless (mdx-entry? e) (entry-rendered-set! e sx))
          sx)))

  (define (entry-headings e) (markdown-headings (render-entry e)))
  )
