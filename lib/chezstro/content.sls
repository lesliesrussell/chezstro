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
;; Types: string number integer boolean date symbol any list (list T).
(library (chezstro content)
  (export define-collection register-collection! reset-content!
          get-collection get-entry
          entry? entry-collection entry-id entry-slug entry-data entry-body entry-file
          entry-ref render-entry entry-headings
          entry-draft?)  ; chezstro-gl3
  (import (chezscheme) (chezstro util) (chezstro context) (chezstro frontmatter) (chezstro markdown))

  (define-record-type entry
    (fields collection id slug data body file (mutable rendered)))

  (define schemas (make-hashtable string-hash string=?))
  (define cache (make-hashtable string-hash string=?))
  (define cache-lock (make-mutex))   ; chezstro-pfu.7.1: pages read it from many threads

  (define (reset-content!)
    (hashtable-clear! schemas)
    (with-mutex cache-lock (hashtable-clear! cache)))

  ;; spec: list of (field type has-default? default)
  (define (register-collection! name spec)
    (hashtable-set! schemas (if (symbol? name) (symbol->string name) name) spec))

  (define-syntax define-collection
    (lambda (x)
      (define (field-spec f)
        (syntax-case f ()
          [(name type) #'(list 'name 'type #f #f)]
          [(name type default) #'(list 'name 'type #t default)]))
      (syntax-case x ()
        [(_ name field ...)
         (with-syntax ([(spec ...) (map field-spec #'(field ...))])
           #'(register-collection! 'name (list spec ...)))])))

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
                     (loop (cdr spec) (append data (list (cons field (cadddr f)))))]
                    [(not present)
                     (error 'content (format "~a: missing required field `~a` (collection ~a)" file field collection))]
                    [(not (type-ok? type (cdr present)))
                     (error 'content (format "~a: field `~a` should be ~s, got ~s" file field type (cdr present)))]
                    [(and (eq? type 'symbol) (string? (cdr present)))
                     (loop (cdr spec) (map (lambda (p) (if (eq? (car p) field) (cons field (string->symbol (cdr p))) p)) data))]
                    [else (loop (cdr spec) data)])))))))

  (define (strip-ext rel)
    (cond [(string-suffix? ".md" rel) (substring rel 0 (- (string-length rel) 3))]
          [(string-suffix? ".mdx" rel) (substring rel 0 (- (string-length rel) 4))]  ; chezstro-kzs
          [(string-suffix? ".ss" rel) (substring rel 0 (- (string-length rel) 3))]
          [else #f]))

  (define (load-entry collection dir rel)
    (let* ([file (path-join dir rel)]
           [id (strip-ext rel)])
      (and id
           (not (exists (lambda (s) (string-prefix? "_" s)) (path-split-segments rel)))
           (let-values ([(data body)
                         (if (or (string-suffix? ".md" rel) (string-suffix? ".mdx" rel))
                             (split-frontmatter (read-file-string file))
                             (values (call-with-input-file file read) ""))])
             (let* ([data (validate collection file (if (list? data) data '()))]
                    [slug (let ([s (alist-ref data 'slug)]) (if (string? s) s id))])
               (make-entry collection id slug data body file #f))))))

  ;; chezstro-gl3
  ;; Entries with `draft: true` are left out of production builds and kept in
  ;; `chezstro dev`. Config (drafts . #t) always keeps them, (drafts . #f)
  ;; never does.
  (define (entry-draft? e) (eq? (alist-ref (entry-data e) 'draft #f) #t))

  (define (drafts-visible?)
    (let ([cfg (let ([c (current-config)]) (and (list? c) (assq 'drafts c)))])
      (if cfg (and (cdr cfg) #t) (current-dev?))))

  ;; All entries of a collection (sorted by id), optionally filtered.
  (define get-collection
    (case-lambda
      [(name) (get-collection name #f)]
      [(name pred)
       (let* ([name (if (symbol? name) (symbol->string name) name)]
              [entries
               (or (with-mutex cache-lock (hashtable-ref cache name #f))   ; chezstro-pfu.7.1
                   (let ([dir (src-path "content" name)])
                     (unless (file-directory? dir)
                       (error 'get-collection (format "no collection directory src/content/~a" name)))
                     (let ([es (filter (lambda (x) x)
                                       (map (lambda (rel) (load-entry name dir rel)) (directory-walk dir)))])
                       (with-mutex cache-lock (hashtable-set! cache name es))
                       es)))])
         (let ([entries (if (drafts-visible?) entries (filter (lambda (e) (not (entry-draft? e))) entries))])  ; chezstro-gl3
           (if pred (filter pred entries) entries)))]))

  ;; Look up by id or slug.
  (define (get-entry name key)
    (find (lambda (e) (or (string=? (entry-id e) key) (string=? (entry-slug e) key)))
          (get-collection name)))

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
        (let ([sx (parameterize ([mdx-enabled? (string-suffix? ".mdx" (entry-file e))]  ; chezstro-kzs
                                 [markdown-frontmatter (entry-data e)])
                    (markdown->sxml (entry-body e)))])
          ;; chezstro-czf: .mdx output can depend on the page rendering it
          ;; ({,(current-url)}), so only plain markdown is cached
          (unless (string-suffix? ".mdx" (entry-file e)) (entry-rendered-set! e sx))
          sx)))

  (define (entry-headings e) (markdown-headings (render-entry e)))
  )
