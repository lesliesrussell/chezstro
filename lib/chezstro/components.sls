#!chezscheme
;; chezstro-jvb
;; Components, slots and islands.
;;
;; A component is a procedure (props children) -> SXML registered under a
;; symbol. Anywhere in a page's SXML, an element whose tag names a registered
;; component is replaced by the component's output, Astro-style:
;;
;;   (define-component (Card title [href "#"])
;;     `(a (@ (class "card") (href ,href)) (h2 ,title) (slot)))
;;
;;   `(Card (@ (title "Docs") (href "/docs/")) (p "Read the docs"))
;;
;; Attribute values are passed through as Scheme values (not just strings),
;; so `(Card (@ (items ,some-list)))` works. Children fill `(slot)`; children
;; carrying `(@ (slot "name"))` fill `(slot (@ (name "name")))`. Slot
;; children act as fallback content when nothing is provided.
;;
;; `(island (@ (component "Counter") (client "visible") (props ,alist)) fallback ...)`
;; renders a <chez-island> that the client runtime hydrates with
;; src/islands/Counter.js. If a Scheme component named Counter exists it is
;; server-rendered as the fallback (SSR + hydration).
(library (chezstro components)
  (export define-component register-component! lookup-component reset-components!
          component-names expand-sxml prop-ref with-component-scope
          component-registry   ; chezstro-pfu.7.1
          component-fields note-component-fields!)   ; chezstro-2tg.7
  (import (chezscheme) (chezstro util) (chezstro html) (chezstro json) (chezstro context) (chezstro css)
          (chezstro server-islands)   ; chezstro-pfu.4
          (only (chezstro fonts) expand-font)   ; chezstro-2tg.5
          (only (chezstro assets) expand-stylesheet expand-script)   ; chezstro-ui2.1, chezstro-ui2.2
          (only (chezstro island-modules) island-module island-ssr-module)   ; chezstro-ui2.2, chezstro-ui2.5
          (chezstro island-ssr)   ; chezstro-2tg.1
          (only (chezstro scheme-islands) render-scheme-island scheme-props->string require-chez-wasm)   ; chezstro-88b.3
          (only (chezstro request) current-request))   ; chezstro-88b.5

  ;; chezstro-pfu.7.1
  ;; The registry is per thread: a build fills one, its project keeps it,
  ;; and each render works on its own copy, so pages rendering at the same
  ;; time never see each other's components.
  (define component-registry (make-thread-parameter (make-eq-hashtable)))
  (define (registry-ref name) (hashtable-ref (component-registry) name #f))

  (define (register-component! name proc)
    (unless (procedure? proc) (error 'register-component! "component must be a procedure" name))
    (hashtable-set! (component-registry) name proc))

  (define (lookup-component name) (registry-ref name))
  ;; a fresh table, never clearing one another thread may be reading
  (define (reset-components!) (component-registry (make-eq-hashtable)))
  (define (component-names) (vector->list (hashtable-keys (component-registry))))

  ;; Run thunk; components it registers are discarded afterwards (so a page's
  ;; own define-component does not leak into later pages).
  (define (with-component-scope thunk)
    (parameterize ([project-registry (or (project-registry) (component-registry))]   ; chezstro-pfu.4
                   [component-registry (hashtable-copy (component-registry) #t)])
      (thunk)))
  ;; chezstro-pfu.4: the registry outside any page's scope, which is what a
  ;; server island's request sees
  (define project-registry (make-thread-parameter #f))

;; chezstro-2tg.7
  ;; What a component declares, for `chezstro check`: proc -> (fields . open?);
  ;; open? when its body reads `props` itself and so may take anything.
  (define fields-table (make-weak-eq-hashtable))
  (define fields-lock (make-mutex))
  (define (note-component-fields! proc fields open?)
    (with-mutex fields-lock (hashtable-set! fields-table proc (cons fields open?))))
  (define (component-fields proc) (with-mutex fields-lock (hashtable-ref fields-table proc #f)))

  (define prop-ref
    (case-lambda
      [(props key) (prop-ref props key #f)]
      [(props key default)
       (let ([p (assq key props)]) (if p (cdr p) default))]))

  ;; (define-component (Name field [field default] ...) body ...)
  ;; Inside body, `props` (alist) and `children` (list) are also bound.
  (define-syntax define-component
    (lambda (x)
      (syntax-case x ()
        [(k (name field ...) body0 body ...)
         (with-syntax ([props (datum->syntax #'k 'props)]
                       ;; chezstro-2tg.7
                       [(fname ...) (map (lambda (f) (syntax-case f () [(v d) #'v] [v #'v])) #'(field ...))]
                       [open? (let mentions? ([x (syntax->datum #'(field ... body0 body ...))])   ; defaults too
                                (cond [(eq? x 'props) #t] [(pair? x) (or (mentions? (car x)) (mentions? (cdr x)))] [else #f]))]
                       [children (datum->syntax #'k 'children)]
                       [((var default) ...)
                        (map (lambda (f)
                               (syntax-case f ()
                                 [(v d) #'(v d)]
                                 [v (identifier? #'v) #'(v #f)]))
                             #'(field ...))])
           ;; A single definition (registering as a side effect) so it is
           ;; also valid inside internal bodies.
           #'(define name
               (let ([proc (lambda (props children)
                             (let* ([var (prop-ref props 'var default)] ...)
                               body0 body ...))])
                 (register-component! 'name proc)
                 (note-component-fields! proc '(fname ...) open?)   ; chezstro-2tg.7
                 proc)))])))

  ;; ------------------------------------------------------------ expansion

  ;; Slots of the component whose output is being expanded: alist name -> nodes.
  (define current-slots (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread

  (define (attrs->props attrs)
    (map (lambda (a) (cons (car a) (if (null? (cdr a)) #t (cadr a)))) attrs))

  (define (slot-name-of node)
    (and (sxml-element? node)
         (let ([v (sxml-attr node 'slot)])
           (and v (if (symbol? v) (symbol->string v) v)))))

  (define (strip-slot-attr node)
    (let ([attrs (filter (lambda (a) (not (eq? (car a) 'slot))) (sxml-attrs node))])
      `(,(car node) ,@(if (null? attrs) '() `((@ ,@attrs))) ,@(sxml-children node))))

  (define (flatten-fragment nodes)
    ;; expanded children may contain fragments; keep them as a flat list
    (apply append
           (map (lambda (n) (if (and (pair? n) (not (symbol? (car n)))) (flatten-fragment n) (list n)))
                (filter (lambda (n) (not (or (not n) (null? n) (eq? n (void))))) nodes))))

  (define (expand-children children) (flatten-fragment (map expand-sxml children)))

  (define (expand-slot node)
    (let* ([name (let ([n (sxml-attr node 'name)]) (cond [(not n) "default"] [(symbol? n) (symbol->string n)] [else n]))]
           [slots (current-slots)]
           [filled (and slots (assoc name slots))])
      (if (and filled (pair? (cdr filled)))
          (cdr filled)  ; already expanded in the caller's context
          (expand-children (sxml-children node)))))

  (define (call-component name proc node)
    ;; Expand each child once, in document order, remembering its slot.
    (let* ([tagged (map (lambda (c)
                          (let ([n (slot-name-of c)])
                            (cons (or n "default") (expand-children (list (if n (strip-slot-attr c) c))))))
                        (flatten-fragment (sxml-children node)))]
           [children (apply append (map cdr tagged))]
           [slots (fold-left (lambda (acc t)
                               (let ([g (assoc (car t) acc)])
                                 (if g
                                     (begin (set-cdr! g (append (cdr g) (cdr t))) acc)
                                     (append acc (list (cons (car t) (cdr t)))))))
                             (list (cons "default" '()))
                             tagged)]
           [out (guard (c [#t (raise (condition
                                       (make-message-condition
                                         (format "in component ~a: ~a" name (condition->string c)))
                                       (make-irritants-condition '())))])
                  (proc (attrs->props (sxml-attrs node)) children))]
           [out (apply-component-styles name out children)])
      (parameterize ([current-slots slots])
        ;; A component whose output root has its own name, e.g. a `nav`
        ;; component returning `(nav ...)`, means the plain element.
        (if (and (sxml-element? out) (eq? (car out) name))
            (expand-plain out)
            (expand-sxml out)))))

  ;; chezstro-7ua
  ;; ------------------------------------------------------------ scoped CSS
  ;;
  ;; (style "css") anywhere in a component's own template is removed, scoped
  ;; to that component and hoisted into the page <head>. Every element of the
  ;; template (including slot content written there, but not the output of
  ;; nested components) gets the component's data-cs-<id> attribute.
  ;; (style (@ (global)) ...) is hoisted unscoped; (style (@ (inline)) ...)
  ;; stays where it is, untouched.

  (define (style-text node)
    (apply string-append (map (lambda (c) (if (string? c) c (format "~a" c))) (sxml-children node))))

  ;; Nodes the caller passed in as children (spliced with ,@children) belong
  ;; to the caller's template: never extract their styles or tag them.
  (define (children-set children)
    (let ([t (make-eq-hashtable)])
      (for-each (lambda (c) (when (pair? c) (hashtable-set! t c #t))) children)
      t))

  ;; -> (values tree-without-styles list-of-(global? . css))
  (define (extract-styles tree skip)
    (let ([found '()])
      (define (walk node)
        (cond
          [(and (pair? node) (hashtable-ref skip node #f)) node]
          [(sxml-element? node)
           (case (car node)
             [(*raw* *comment* *doctype* @) node]
             [(style)
              (if (sxml-attr node 'inline)
                  (rebuild node (filter (lambda (a) (not (eq? (car a) 'inline))) (sxml-attrs node)) (sxml-children node))
                  (begin (set! found (cons (cons (and (sxml-attr node 'global) #t) (style-text node)) found))
                         #f))]
             [else (rebuild node (sxml-attrs node) (map walk (sxml-children node)))])]
          [(pair? node) (map walk node)]
          [else node]))
      (let ([t (walk tree)]) (values t (reverse found)))))

  (define (rebuild node attrs children)
    `(,(car node) ,@(if (null? attrs) '() `((@ ,@attrs))) ,@children))

  (define (tag-template tree attr self skip)
    (define (walk node root?)
      (cond
        [(and (pair? node) (hashtable-ref skip node #f)) node]
        [(sxml-element? node)
         (case (car node)
           [(*raw* *comment* *doctype* @ style) node]
           [(slot island) (rebuild node (sxml-attrs node) (map (lambda (c) (walk c #f)) (sxml-children node)))]
           [else
            (let ([children (map (lambda (c) (walk c #f)) (sxml-children node))])
              (if (and (lookup-component (car node)) (not (and root? (eq? (car node) self))))
                  (rebuild node (sxml-attrs node) children)   ; nested component: tag only its slot content
                  (rebuild node (append (sxml-attrs node) (list (list attr #t))) children)))])]
        [(pair? node) (map (lambda (c) (walk c root?)) node)]
        [else node]))
    (walk tree #t))

  (define (apply-component-styles name out children)
    (let*-values ([(skip) (children-set children)]
                  [(out styles) (extract-styles out skip)])
      (if (null? styles)
          out
          (let* ([id (scope-id name)]
                 [scoped? (exists (lambda (s) (not (car s))) styles)]
                 [css (map (lambda (s) (if (car s) (cdr s) (scope-css (cdr s) id))) styles)])
            (let ([out (if scoped? (tag-template out (scope-attr-name id) name skip) out)])
              (if (page-styles)
                  (begin (for-each note-style! css) out)
                  ;; no page collector (rendering outside a build): keep inline
                  (list `(style ,(string-join css "\n")) out)))))))

;; chezstro-wy2
  ;; In dev, how long the server took to render an island (ms), for the
  ;; toolbar's audit
  (define (render-time-attr html ms)
    (if (and html (current-dev?)) `((server-render-time ,(number->string ms))) '()))

  (define (expand-island node)
    (let* ([props (attrs->props (sxml-attrs node))]
           [name (let ([c (prop-ref props 'component)]) (if (symbol? c) (symbol->string c) c))]
           [_ (unless (string? name) (error 'island "island needs (component \"Name\")" node))]
           [client (let ([c (prop-ref props 'client "load")]) (if (symbol? c) (symbol->string c) c))]
           ;; chezstro-2tg.1: a framework component with no client is static, as in Astro
           [static? (and (prop-ref props 'framework) (not (assq 'client (sxml-attrs node))))]
           [island-props (prop-ref props 'props '())]
           [media (prop-ref props 'media)]
           [framework (let ([f (prop-ref props 'framework)]) (if (symbol? f) (symbol->string f) f))]   ; chezstro-apz
           [ssr (lookup-component (string->symbol (or name "")))])
      (unless (string? name) (error 'island "island needs (component \"Name\")" node))
      (unless (member client '("load" "idle" "visible" "media" "only"))
        (error 'island "client must be load, idle, visible, media or only" client))
      ;; chezstro-apz
      (when (and framework (not (member framework '("react" "preact" "vue" "svelte" "solid" "scheme"))))   ; chezstro-88b.3
        (error 'island "framework must be react, preact, vue, svelte, solid or scheme" framework))
      (if (equal? framework "scheme")
          (expand-scheme-island node name client static? island-props media)   ; chezstro-88b.3
      ;; chezstro-2tg.1: framework components render on the server (Node);
      ;; with no client they stay HTML, with client "only" browser-only
      (let* ([prefix (and (member framework '("react" "svelte" "solid")) (next-island-prefix!))]   ; chezstro-ui2.14, chezstro-ui2.5
             ;; chezstro-ui2.5: Svelte and Solid render from their server build
             [ssr-module (and (member framework '("svelte" "solid")) (not (string=? client "only")) (island-ssr-module name))]
             [_ (when (and (member framework '("svelte" "solid")) (not (string=? client "only")) (not ssr-module))
                  (error 'island (format "island ~a: a ~a island renders on the server from ~a; give a precompiled one (client \"only\")"
                                         name (if (string=? framework "svelte") "Svelte" "Solid")
                                         (if (string=? framework "svelte") (format "src/islands/~a.svelte" name)
                                             (format "src/islands/~a.jsx or .tsx (importing solid-js)" name)))))]
             ;; chezstro-l56: each component's CSS under its id
             [_ (when ssr-module (for-each note-style! (cdr ssr-module)))]
             [t0 (real-time)]   ; chezstro-wy2
             [server-html (and framework (not (string=? client "only"))
                              (render-framework-island name framework
                                                       ;; chezstro-ui2.2: a TypeScript or JSX island, compiled
                                                       (or (and ssr-module (car ssr-module))   ; chezstro-ui2.5
                                                           (island-module name) (src-path "islands" (string-append name ".js")))
                                                       (if (null? island-props) "{}" (json->string island-props))
                                                       prefix))]
             [ms (- (real-time) t0)])   ; chezstro-wy2
      (if static?
          `(*raw* ,server-html)
      (begin
      (note-island! name)
      `(chez-island (@ (component ,name)
                       (client ,client)
                       ,@(if media `((media ,media)) '())
                       ,@(if framework `((framework ,framework)) '())
                       ,@(if server-html '((ssr "")) '())   ; chezstro-2tg.1: hydrate, don't mount
                       ,@(render-time-attr server-html ms)   ; chezstro-wy2
                       ,@(if (and prefix (not static?)) `((prefix ,prefix)) '())   ; chezstro-ui2.14
                       (props ,(if (null? island-props) "{}" (json->string island-props)))
                       ;; chezstro-xm6: transition-name / transition-persist on islands
                       ,@(transition-attrs (filter (lambda (a) (memq (car a) '(transition-name transition-persist id)))
                                                   (sxml-attrs node))))
         ,@(cond
             [server-html `((*raw* ,server-html))]   ; chezstro-2tg.1
             ;; chezstro-2tg.1: children are what shows until the component mounts
             [(pair? (sxml-children node)) (expand-children (sxml-children node))]
             [(string=? client "only") '()]
             [ssr (list (call-component name ssr `(,(string->symbol name) (@ ,@(map (lambda (p) (list (car p) (cdr p))) island-props)))))]
             [else '()]))))))))

;; chezstro-88b.3
  ;; (island (@ (component "Counter") (framework "scheme") ...)): Counter.ss's
  ;; render on the server, its mount in the browser (chez-wasm); with no
  ;; client it's HTML only, and needs no chez-wasm
  (define (expand-scheme-island node name client static? island-props media)
    (let* ([props-text (and (not static?) (scheme-props->string island-props))]   ; chezstro-88b.5: HTML only writes none
           ;; chezstro-88b.5: a build needs it; a page rendered per request uses what the build compiled
           [_ (unless (or static? (current-request)) (require-chez-wasm (format "island ~a" name)))]
           [t0 (real-time)]   ; chezstro-wy2
           [html (and (not (string=? client "only")) (render-scheme-island name island-props))]
           [ms (- (real-time) t0)])   ; chezstro-wy2
      (cond
        [static?
         (unless html
           (error 'island (format "island ~a has no client, so it's HTML only, but src/islands/~a.ss doesn't define render" name name)))
         html]
        [else
         (note-island! name)
         `(chez-island (@ (component ,name)
                          (client ,client)
                          ,@(if media `((media ,media)) '())
                          (framework "scheme")
                          ,@(if html '((ssr "")) '())
                          ,@(render-time-attr html ms)   ; chezstro-wy2
                          (props "{}")
                          (scheme-props ,props-text)
                          ,@(transition-attrs (filter (lambda (a) (memq (car a) '(transition-name transition-persist id)))
                                                      (sxml-attrs node))))
            ,@(cond [html (list html)]
                    [(pair? (sxml-children node)) (expand-children (sxml-children node))]
                    [else '()]))])))

;; chezstro-pfu.4
  ;; (server-island (@ (component "Name") (props alist)) fallback ...)
  (define (expand-server-island node)
    (let* ([props (attrs->props (sxml-attrs node))]
           [name (let ([c (prop-ref props 'component)]) (if (symbol? c) (symbol->string c) c))]
           [island-props (prop-ref props 'props '())])
      (unless (valid-island-name? name)
        (error 'server-island "server-island needs (component \"Name\"): letters, digits, - and _" node))
      (unless (lookup-component (string->symbol name))
        (error 'server-island (format "no component ~a: a server island renders a component from src/components/" name)))
      (unless (eq? (hashtable-ref (or (project-registry) (component-registry)) (string->symbol name) #f)   ; chezstro-2tg.9: same one
                   (lookup-component (string->symbol name)))
        (error 'server-island (format "~a is defined in the page; a server island's component must be in src/components/, where its request can find it" name)))
      (unless (and (list? island-props) (for-all (lambda (p) (and (pair? p) (symbol? (car p)))) island-props))
        (error 'server-island (format "~a: props must be an alist like ((user . \"ada\"))" name)))
      (server-island-placeholder name island-props (expand-children (sxml-children node))
                                 (next-island-prefix!))))   ; chezstro-ui2.14

  (define (expand-sxml node)
    (cond
      [(sxml-element? node)
       (case (car node)
         [(*raw* *comment* *doctype*) node]
         [(slot) (let ([r (expand-slot node)]) r)]
         [(island) (expand-island node)]
         [(server-island) (expand-server-island node)]   ; chezstro-pfu.4
         [else
          (let ([proc (lookup-component (car node))])
            (cond
              [proc (call-component (car node) proc node)]
              ;; chezstro-2tg.5: built in, unless the project defines its own
              [(eq? (car node) 'Font) (expand-font (attrs->props (sxml-attrs node)))]
              ;; chezstro-ui2.1
              [(eq? (car node) 'Stylesheet) (expand-stylesheet (attrs->props (sxml-attrs node)))]
              [(eq? (car node) 'Script) (expand-script (attrs->props (sxml-attrs node)))]   ; chezstro-ui2.2
              [else (expand-plain node)]))])]
      [(pair? node) (expand-children node)]
      [else node]))

  ;; chezstro-n2v: transition-name / transition-persist, like Astro's
  ;; transition:name and transition:persist.
  (define (transition-attrs attrs)
    (if (not (or (assq 'transition-name attrs) (assq 'transition-persist attrs)))
        attrs
        (let* ([tname (let ([a (assq 'transition-name attrs)]) (and a (pair? (cdr a)) (cadr a)))]
               [persist (let ([a (assq 'transition-persist attrs)]) (and a (if (pair? (cdr a)) (cadr a) #t)))]
               [id (let ([a (assq 'id attrs)]) (and a (pair? (cdr a)) (cadr a)))]
               [rest (filter (lambda (a) (not (memq (car a) '(transition-name transition-persist style)))) attrs)]
               [style (let ([a (assq 'style attrs)]) (and a (pair? (cdr a)) (cadr a)))])
          (when tname
            (let ([t (if (symbol? tname) (symbol->string tname) tname)])
              (unless (and (string? t) (> (string-length t) 0)
                           (for-all (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\- #\_)))) (string->list t)))
                (error 'transition-name "must be letters, digits, - or _" tname))))
          (let* ([tname (and tname (if (symbol? tname) (symbol->string tname) tname))]
                 ;; chezstro-ui2.8: with a CSP, a hoisted rule (style attributes are blocked)
                 [rule? (and tname (config-ref 'csp #f) (page-styles) #t)]
                 [_ (when rule? (note-style! (format "[data-chz-vt=\"~a\"]{view-transition-name:~a}" tname tname)))]
                 [style (cond [rule? style]
                              [(and tname style) (string-append style "; view-transition-name: " tname)]
                              [tname (string-append "view-transition-name: " tname)]
                              [else style])]
                 [persist-key (cond [(not persist) #f]
                                    [(string? persist) persist]
                                    [id id]
                                    [tname tname]
                                    [else (error 'transition-persist "needs a value, an id or a transition-name")])])
            (append rest
                    (if style `((style ,style)) '())
                    (if rule? `((data-chz-vt ,tname)) '())   ; chezstro-ui2.8
                    (if persist-key `((data-chz-persist ,persist-key)) '()))))))

  (define (expand-plain node)
    (let ([attrs (transition-attrs (sxml-attrs node))])
      `(,(car node) ,@(if (null? attrs) '() `((@ ,@attrs)))
        ,@(expand-children (sxml-children node)))))
  )
