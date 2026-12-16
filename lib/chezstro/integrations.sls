#!chezscheme
;; chezstro-x8u
;; Integrations (plugins). A project lists them in chezstro.config.ss:
;;
;;   (integrations . ("src/integrations/reading-time.ss" "sitemap"))
;;
;; A path names a file evaluated in the page environment whose last value is
;; an integration; a bare name picks a built-in. An integration is built with
;;
;;   (integration "name"
;;     'config             (lambda (config) config)    ; return the new alist
;;     'build-start        (lambda (out-dir) ...)
;;     'transform-markdown (lambda (nodes) nodes)      ; SXML from every markdown render
;;     'transform-html     (lambda (html url) html)    ; every emitted .html page
;;     'build-done         (lambda (out-dir pages) ...) ; pages: (url . file) pairs
;;     'dev-request        (lambda (method path) #f))  ; or (status content-type body)
;;
;; Hooks run in list order.
(library (chezstro integrations)
  (export integration integration? integration-name integration-hooks
          known-hooks integration-procs builtin-integration
          active-integrations set-active-integrations!
          sitemap-integration
          dev-toolbar-apps)   ; chezstro-ui2.9
  (import (chezscheme) (chezstro util) (chezstro html) (chezstro context) (chezstro i18n))

  (define-record-type (integration-rec make-integration integration?)
    (fields name hooks))   ; hooks: alist symbol -> procedure

  (define (integration-name i) (integration-rec-name i))
  (define (integration-hooks i) (integration-rec-hooks i))

  (define known-hooks '(config build-start transform-markdown transform-html build-done dev-request))

  (define (integration name . plist)
    (unless (and (string? name) (> (string-length name) 0))
      (error 'integration "first argument must be a name string" name))
    (let loop ([ps plist] [acc '()])
      (cond
        [(null? ps) (make-integration name (reverse acc))]
        [(or (null? (cdr ps)) (not (symbol? (car ps))))
         (error 'integration (format "~a: expected 'hook-name procedure pairs" name) ps)]
        ;; chezstro-ui2.9: a dev toolbar app, data rather than a hook
        [(eq? (car ps) 'dev-toolbar-app)
         (loop (cddr ps) (cons (cons 'dev-toolbar-app (check-toolbar-app name (cadr ps))) acc))]
        [(not (memq (car ps) known-hooks))
         (error 'integration (format "~a: unknown hook ~a (known: ~a)" name (car ps) known-hooks))]
        [(not (procedure? (cadr ps)))
         (error 'integration (format "~a: hook ~a must be a procedure" name (car ps)))]
        [else (loop (cddr ps) (cons (cons (car ps) (cadr ps)) acc))])))

;; chezstro-ui2.9
  ;; 'dev-toolbar-app '((id . "tokens") (name . "Tokens") (icon . "<svg ...>")
  ;; (entry . "src/toolbar/tokens.js")): a button on the dev toolbar whose
  ;; module the toolbar imports. icon is optional: SVG markup or a short text.
  (define (check-toolbar-app who app)
    (define (bad msg . args) (error 'integration (apply format (string-append "~a: dev-toolbar-app " msg) who args)))
    (unless (and (list? app) (for-all (lambda (p) (and (pair? p) (symbol? (car p)))) app))
      (bad "must be an alist ((id . \"x\") (name . \"X\") (entry . \"src/toolbar/x.js\"))"))
    (for-each (lambda (p) (unless (memq (car p) '(id name icon entry)) (bad "has an unknown key ~a (known: id name icon entry)" (car p)))) app)
    (for-each (lambda (k) (let ([v (assq k app)]) (unless (and v (string? (cdr v)) (> (string-length (cdr v)) 0)) (bad "needs ~a, a string" k))))
              '(id name entry))
    (let ([id (cdr (assq 'id app))] [entry (cdr (assq 'entry app))] [icon (assq 'icon app)])
      (unless (for-all (lambda (c) (or (char-lower-case? c) (char-numeric? c) (char=? c #\-))) (string->list id))
        (bad "id ~s: use lowercase letters, digits and -" id))
      (unless (let ([e (string-downcase entry)]) (or (string-suffix? ".js" e) (string-suffix? ".mjs" e)))
        (bad "entry ~s must be a .js or .mjs file" entry))
      ;; its folder is served: one of the project's own, not the project itself
      (let ([segs (string-split entry #\/)])
        (when (or (string-prefix? "/" entry) (< (length segs) 2)
                  (and (= (length segs) 2) (string=? (car segs) "src"))   ; not all of src/
                  (exists (lambda (s) (or (member s '("" "." "..")) (string-prefix? "." s))) segs))
          (bad "entry ~s: give a path in a folder of the project (src/toolbar/app.js), without . or .. parts" entry)))
      (when (and icon (not (string? (cdr icon)))) (bad "icon must be a string"))
      app))

  ;; The apps of a list of integrations: (integration-name . app) in order;
  ;; an id twice is an error.
  (define (dev-toolbar-apps integrations)
    (let ([apps (apply append   ; every one, not only the first
                       (map (lambda (i) (map (lambda (h) (cons (integration-name i) (cdr h)))
                                             (filter (lambda (h) (eq? (car h) 'dev-toolbar-app)) (integration-hooks i))))
                            integrations))])
      (let loop ([l apps] [seen '()])
        (when (pair? l)
          (let ([id (cdr (assq 'id (cdar l)))])
            (let ([prev (assoc id seen)])
              (when prev (error 'integration (format "~a and ~a: two dev toolbar apps have the id ~s" (cdr prev) (caar l) id))))
            (loop (cdr l) (cons (cons id (caar l)) seen)))))
      apps))

  ;; Procedures for hook across integrations, as (name . proc) in order.
  (define (integration-procs integrations hook)
    (fold-right (lambda (i acc)
                  (let ([p (assq hook (integration-hooks i))])
                    (if p (cons (cons (integration-name i) (cdr p)) acc) acc)))
                '() integrations))

  ;; The integrations of the last successful build (read by the dev server).
  (define active '())
  (define (active-integrations) active)
  (define (set-active-integrations! l) (set! active l))

  ;; ------------------------------------------------------------ built-ins

  (define (strip-slash s) (if (string-suffix? "/" s) (substring s 0 (- (string-length s) 1)) s))

  ;; sitemap.xml for every page when `site` is configured, with hreflang
  ;; alternates between translations (i18n).
  (define sitemap-integration
    (integration "sitemap"
      'build-done
      (lambda (out-dir pages)
        (let ([site (config-ref 'site #f)])
          (when (and site (not (file-exists? (path-join out-dir "sitemap.xml"))))
            (let* ([site (strip-slash site)]
                   [base (config-ref 'base "/")]
                   [urls (filter (lambda (p) (and (string-suffix? ".html" (cdr p))
                                                  (not (member (cdr p) '("404.html" "500.html")))))
                                 pages)]
                   [abs (lambda (u) (string-append site (if (string=? base "/") u (path-join base u))))]
                   [groups (let ([h (make-hashtable string-hash string=?)])
                             (when (i18n-enabled?)
                               (for-each (lambda (p)
                                           (let ([k (strip-locale (car p))])
                                             (hashtable-set! h k (cons (cons (url-locale (car p)) (car p)) (hashtable-ref h k '())))))
                                         urls))
                             h)]
                   [alternates (lambda (u)
                                 (let ([g (if (i18n-enabled?) (reverse (hashtable-ref groups (strip-locale u) '())) '())])
                                   (if (< (length g) 2)
                                       '()
                                       (map (lambda (lp) `(xhtml:link (@ (rel "alternate") (hreflang ,(car lp)) (href ,(abs (cdr lp))))))
                                            g))))])
              (write-file-string
                (path-join out-dir "sitemap.xml")
                (sxml->xml
                  `(urlset (@ (xmlns "http://www.sitemaps.org/schemas/sitemap/0.9")
                              ,@(if (i18n-enabled?) '((xmlns:xhtml "http://www.w3.org/1999/xhtml")) '()))
                     ,@(map (lambda (p) `(url (loc ,(abs (car p))) ,@(alternates (car p)))) urls))))))))))

  (define (builtin-integration name)
    (cond [(string=? name "sitemap") sitemap-integration]
          [else #f]))
  )
