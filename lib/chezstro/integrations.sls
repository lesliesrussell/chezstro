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
          dev-toolbar-apps   ; chezstro-ui2.9
          robots-integration analytics-integration)   ; chezstro-ui2.10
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
          [(string=? name "robots") robots-integration]   ; chezstro-ui2.10
          [(string=? name "analytics") analytics-integration]
          [else #f]))

;; chezstro-ui2.10
  ;; robots.txt, unless public/ has one:
  ;;   (robots . ((policies . (((user-agent . "*") (allow . ("/")) (disallow . ("/admin/")))))
  ;;              (sitemap . #t)))
  ;; With no policies, every crawler may read everything. The sitemap line
  ;; needs `site`, and the sitemap on.
  (define robots-integration
    (integration "robots"
      'build-done
      (lambda (out-dir pages)
        (let ([dest (path-join out-dir "robots.txt")])
          (unless (file-exists? dest)
            (let* ([cfg (let ([c (config-ref 'robots '())])
                          (unless (and (list? c) (for-all (lambda (e) (and (pair? e) (memq (car e) '(policies sitemap)))) c))
                            ;; a typo mustn't open everything up
                            (error 'robots "(robots . (...)) takes (policies . (...)) and (sitemap . #t/#f)" c))
                          c)]
                   [policies (alist-ref cfg 'policies '(((user-agent . "*") (allow . ("/")))))]
                   [strings (lambda (v k) (cond [(string? v) (list v)]
                                                [(and (list? v) (for-all string? v)) v]
                                                [else (error 'robots (format "~a takes a path or a list of paths" k) v)]))]
                   [line (lambda (k v) (when (or (string-index v #\newline) (string-index v #\return)) (error 'robots "no line breaks in a value" v)) (string-append k ": " v "\n"))]
                   [site (config-ref 'site #f)]
                   ;; the sitemap is written: on by default, or listed by name
                   [sitemap? (and (alist-ref cfg 'sitemap #t) site
                                  (or (config-ref 'sitemap #t)
                                      (let ([l (config-ref 'integrations '())]) (and (list? l) (or (member "sitemap" l) (memq 'sitemap l)) #t))))])
              (unless (and (list? policies) (pair? policies) (for-all (lambda (p) (and (list? p) (for-all pair? p))) policies))
                (error 'robots "policies is a list of alists, each with a user-agent" policies))
              (write-file-string dest
                (string-append
                  (apply string-append
                    (map (lambda (p)
                           (for-each (lambda (e) (unless (memq (car e) '(user-agent allow disallow crawl-delay))
                                                   (error 'robots (format "unknown key ~a (known: user-agent allow disallow crawl-delay)" (car e)))))
                                     p)
                           (string-append
                             (apply string-append (map (lambda (a) (line "User-agent" a)) (strings (alist-ref p 'user-agent "*") 'user-agent)))
                             (apply string-append (map (lambda (a) (line "Allow" a)) (strings (alist-ref p 'allow '()) 'allow)))
                             (apply string-append (map (lambda (a) (line "Disallow" a)) (strings (alist-ref p 'disallow '()) 'disallow)))
                             (let ([d (alist-ref p 'crawl-delay #f)])
                               (cond [(not d) ""]
                                     [(and (integer? d) (exact? d) (>= d 0)) (line "Crawl-delay" (number->string d))]
                                     [else (error 'robots "crawl-delay is a whole number of seconds" d)]))
                             "\n"))
                         policies))
                  (if sitemap?
                      (line "Sitemap" (string-append (strip-slash site) (strip-slash (config-ref 'base "/")) "/sitemap.xml"))
                      "")))))))))

  ;; Analytics, in built pages only (not `chezstro dev`), with no inline
  ;; script, so a Content Security Policy needs only the provider's site:
  ;;   (analytics . ((plausible . "example.com")))
  ;;   (analytics . ((google . "G-XXXXXXX")))
  ;;   (analytics . ((umami . ((website-id . "...") (src . "https://cloud.umami.is/script.js")))))
  ;;   (analytics . ((fathom . "ABCDEFG")))
  (define (analytics-config)
    (let ([c (config-ref 'analytics '())])
      (unless (and (list? c) (for-all pair? c)) (error 'analytics "(analytics . ((provider . id))) takes an alist" c))
      (for-each (lambda (e) (unless (memq (car e) '(plausible google umami fathom))
                              (error 'analytics (format "unknown provider ~a (known: plausible google umami fathom)" (car e)))))
                c)
      c))
  (define (safe-id who v)
    (unless (and (string? v) (> (string-length v) 0)
                 (for-all (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\- #\_ #\.)))) (string->list v)))
      (error 'analytics (format "~a: expected an id or domain of letters, digits, - _ and ." who) v))
    v)
  (define (https-src who src)
    (unless (and (string? src) (string-prefix? "https://" src)
                 (not (exists (lambda (c) (or (memv c '(#\" #\< #\> #\space #\')) (char<? c #\space))) (string->list src))))
      (error 'analytics (format "~a: src is an https URL" who) src))
    src)
  (define (analytics-tags)
    (apply string-append
      (map (lambda (e)
             (case (car e)
               [(plausible)   ; a domain ("a.com,b.com" for several), or ((domain . ...) (src . ...)) self-hosted
                (let* ([o (cdr e)]
                       [_ (unless (or (string? o) (and (list? o) (for-all (lambda (e) (and (pair? e) (memq (car e) '(domain src)))) o)))
                            (error 'analytics "plausible: a domain, or ((domain . \"example.com\") (src . \"https://...\"))" o))]
                       [domain (if (string? o) o (alist-ref o 'domain #f))]
                       [src (if (string? o) "https://plausible.io/js/script.js" (https-src 'plausible (alist-ref o 'src "https://plausible.io/js/script.js")))])
                  (for-each (lambda (d) (safe-id 'plausible d)) (string-split (or domain "") #\,))
                  (format "<script defer data-domain=\"~a\" src=\"~a\"></script>" domain src))]
               [(fathom) (format "<script defer data-site=\"~a\" src=\"https://cdn.usefathom.com/script.js\"></script>" (safe-id 'fathom (cdr e)))]
               [(google)
                (let ([id (safe-id 'google (cdr e))])
                  (format "<script async src=\"https://www.googletagmanager.com/gtag/js?id=~a\"></script><script src=\"~a\"></script>"
                          id (string-append (strip-slash (config-ref 'base "/")) "/_chezstro/gtag.js")))]
               [(umami)
                (let* ([o (cdr e)]
                       [id (safe-id 'umami (alist-ref o 'website-id #f))]
                       [src (https-src 'umami (alist-ref o 'src "https://cloud.umami.is/script.js"))])
                  (format "<script defer data-website-id=\"~a\" src=\"~a\"></script>" id src))]))
           (analytics-config))))
  (define analytics-integration
    (integration "analytics"
      'transform-html
      (lambda (html url)
        (if (current-dev?)
            html
            (let ([tags (analytics-tags)])
              (if (string=? tags "")
                  html
                  ;; before </head>, else after a leading doctype, else first
                  (let ([i (ci-index html "</head>")])
                    (cond
                      [i (string-append (substring html 0 i) tags (substring html i (string-length html)))]
                      [(and (eqv? (ci-index html "<!doctype") 0) (string-index html #\>))
                       => (lambda (gt) (string-append (substring html 0 (+ gt 1)) tags (substring html (+ gt 1) (string-length html))))]
                      ;; a fragment (an htmx partial) is no page to count
                      [else html]))))))
      ;; Google's setup, as a file of its own
      'build-done
      (lambda (out-dir pages)
        (let ([g (assq 'google (analytics-config))])
          (when g
            (write-file-string (path-join out-dir "_chezstro" "gtag.js")
              (format "window.dataLayer = window.dataLayer || [];\nfunction gtag() { dataLayer.push(arguments); }\ngtag('js', new Date());\ngtag('config', '~a');\n"
                      (safe-id 'google (cdr g)))))))))
  (define (ci-index s sub)
    (let ([n (string-length s)] [m (string-length sub)])
      (let loop ([i 0])
        (cond [(> (+ i m) n) #f]
              [(let cmp ([k 0]) (or (= k m) (and (char-ci=? (string-ref s (+ i k)) (string-ref sub k)) (cmp (+ k 1))))) i]
              [else (loop (+ i 1))]))))
  )
