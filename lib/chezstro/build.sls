#!chezscheme
;; chezstro-jvb
;; The static site builder.
;;
;; Project layout (all optional except src/pages):
;;   chezstro.config.ss    one alist: ((site . "https://x.dev") (base . "/") (out-dir . "dist") ...)
;;   public/               copied verbatim to the output
;;   src/pages/            routes (see router.sls)
;;   src/layouts/          components, loaded before pages
;;   src/components/       components, loaded before pages
;;   src/content/          collections (+ config.ss for schemas)
;;   src/islands/          client-side JS modules for (island ...) elements
;;   src/middleware.ss     (define (on-request next) ...) around every page
;;
;; A .ss page is a sequence of top-level forms evaluated in a fresh copy of the
;; project environment with `params`, `props` and `url` bound; the value of
;; the last form is the page. Dynamic routes define `get-static-paths`, which
;; is evaluated on its own (it cannot see the page's other definitions, as in
;; Astro) and returns a list of (static-path params [props]).
(library (chezstro build)
  (export build-site load-config default-config
          build-result? build-result-pages build-result-out-dir build-result-millis
          inject-before-head-close
          build-out-dir-override  ; chezstro-s5o
          ;; chezstro-px0
          build-result-project build-result-on-demand
          open-project project? project-out-dir project-config project-dev? project-on-demand with-project render-on-demand
          project-actions render-action  ; chezstro-pfu.2
          render-server-island  ; chezstro-pfu.4
          render-component-in render-path-in project-with-out-dir project-root   ; chezstro-ui2.12
          styles-html   ; chezstro-l56
          project-integrations   ; chezstro-ase
          static-problems  ; chezstro-2tg.7
          project-components  ; chezstro-pfu.7.1
          on-demand-page?)
  (import (chezscheme)
          (chezstro util) (chezstro html) (chezstro markdown) (chezstro frontmatter)
          (chezstro context) (chezstro components) (chezstro content)
          (only (chezstro island-ssr) reset-island-ssr!)   ; chezstro-2tg.1
          (chezstro router) (chezstro runtime) (chezstro images) (chezstro highlight) (chezstro redirects)
          (chezstro deploy)  ; chezstro-r4d.5
          (only (chezstro css) minify-css)  ; chezstro-ui2.3
          (only (chezstro csp) csp-meta csp-setting)  ; chezstro-ui2.8
          (only (chezstro scheme-islands) scheme-island-source emit-scheme-islands! wasm-script-sources reset-scheme-islands!)  ; chezstro-88b.4
          (chezstro i18n) (chezstro integrations)
          (chezstro request) (chezstro json)  ; chezstro-apz: json
          (chezstro session)  ; chezstro-pfu.3
          (chezstro actions)  ; chezstro-pfu.2
          (chezstro env)  ; chezstro-pfu.5
          (chezstro server-islands)  ; chezstro-pfu.4
          (only (chezstro sodium) aead-random-nonce?)
          (only (chezstro fonts) reset-fonts! prepare-fonts! font-source-files font-cache-dir)   ; chezstro-2tg.5
          (only (chezstro assets) reset-assets! prepare-assets! asset-manifest-files)   ; chezstro-ui2.1, chezstro-ui2.2
          (only (chezstro island-modules) island-source compiled-island-ext? emit-island-modules! reset-island-modules!
                maybe-minify-js))   ; chezstro-ui2.2

  (define default-config
    '((site . #f)
      (base . "/")
      (out-dir . "dist")
      (format . directory)     ; or file: /about.html instead of /about/
      (sitemap . #t)           ; writes sitemap.xml when `site` is set
      (highlight . #t)         ; chezstro-9yf: syntax-highlight code blocks
      (code-theme . "ember")))  ; ember | paper | auto | none

  ;; chezstro-9yf
  ;; (Code (@ (lang "js") (code "...") (meta "{2} title=\"x\"")))  or the code as text children.
  (define (code-component props children)
    (let* ([get (lambda (k) (let ([p (assq k props)]) (and p (cdr p))))]
           [code (or (get 'code) (apply string-append (filter string? children)))]
           [lang (let ([l (get 'lang)]) (cond [(symbol? l) (symbol->string l)] [(string? l) l] [else ""]))])
      (code-block code (string-append lang " " (or (get 'meta) "")))))

  ;; chezstro-n2v
  ;; (ViewTransitions) in <head>: native cross-document view transitions (no
  ;; JS). (ViewTransitions (@ (router #t))): also the client router.
  (define native-transitions-css
    "@view-transition{navigation:auto}@media (prefers-reduced-motion: reduce){@view-transition{navigation:none}}")

  (define (view-transitions-component props children)
    (let ([router? (let ([p (assq 'router props)]) (and p (cdr p) #t))])
      `((style (@ (global)) ,native-transitions-css)
        ,@(if router?
              `((meta (@ (name "chezstro-router") (content "on")))
                (script (@ (type "module") (src ,(path-join (config-ref 'base "/") "_chezstro/router.js")))))
              '()))))

  (define-record-type build-result
    (fields pages out-dir millis
            project on-demand))   ; chezstro-px0

  ;; chezstro-px0
  ;; An opened project: everything needed to render pages later, per request.
  (define-record-type project
    (fields root config dev? out-dir integrations base-env evaluator md-transforms highlight? on-demand
            middleware   ; chezstro-pfu.1: procedure or #f
            actions      ; chezstro-pfu.2: action table or #f
            components   ; chezstro-pfu.7.1: the component registry the build filled
            runners      ; chezstro-pfu.7.4: route file -> compiled page procedure
            env))        ; chezstro-pfu.5: the resolved (env ...) variables, or #f

  (define (with-project p thunk)
    (parameterize ([current-root (project-root p)] [current-config (project-config p)]
                   [current-dev? (project-dev? p)] [current-out-dir (project-out-dir p)]
                   [highlighting? (project-highlight? p)]
                   [markdown-evaluator (project-evaluator p)]
                   [markdown-transforms (project-md-transforms p)]
                   ;; chezstro-pfu.7.1: a copy, so a request can't change the project's
                   [component-registry (hashtable-copy (project-components p) #t)]
                   [current-env (project-env p)]   ; chezstro-pfu.5
                   [toolbar-apps (dev-toolbar-apps (project-integrations p))])   ; chezstro-ui2.9
      (thunk)))
  (define toolbar-apps (make-thread-parameter '()))   ; chezstro-ui2.9: (integration . app)

  ;; When set (an escape procedure), build-site returns the project right
  ;; before writing output: preview/serve open a project without building.
  (define open-only (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread

  (define (open-project root dev?)
    (call/1cc (lambda (k) (parameterize ([open-only k]) (build-site root dev?)))))

  (define (output-mode)
    (let ([o (config-ref 'output 'static)]) (if (string? o) (string->symbol o) o)))

  ;; (define prerender #f) / #t in a page overrides (output . server|static).
  ;; chezstro-3kh: the value may be any expression (e.g. reading config or
  ;; an environment variable); it is evaluated at build time, in a copy of
  ;; the project environment, and must be a boolean.
  (define on-demand-page?
    (case-lambda
      [(forms) (on-demand-page? forms #f)]
      [(forms env)
       (let ([f (find (lambda (x) (and (pair? x) (eq? (car x) 'define) (pair? (cdr x)) (eq? (cadr x) 'prerender) (pair? (cddr x))))
                      forms)])
         (if (not f)
             (eq? (output-mode) 'server)
             (let* ([expr (caddr f)]
                    [v (if (boolean? expr)
                           expr
                           (guard (c [#t (fail "(define prerender ...) could not be evaluated at build time:\n  ~a" (condition->string c))])
                             (eval expr (if env (copy-environment env #t) (copy-environment (fresh-base-env) #t)))))])
               (unless (boolean? v) (fail "prerender must be #t or #f, got ~s" v))
               (not v))))]))

  ;; Render an on-demand route for a request. -> response record, with a
  ;; Content-Type: text/html for pages, from the URL for endpoints, unless
  ;; the page set one.
  ;; chezstro-pfu.1: the project's middleware runs around the page; rematch
  ;; (path -> (route params path) or a response) makes (next "/path") work.
  ;; The page and the middleware each have their own response state: what
  ;; the page sets is in the response (next) returns. What the middleware
  ;; sets before (next) is a default the page can change; what it sets
  ;; after (or without ever calling next) wins.
  (define render-on-demand
    (case-lambda
      [(p route params req) (render-on-demand p route params req #f)]
      [(p route params req rematch)
       (handle-request p req (list "pages" (route-file route)) params
         (lambda ()
           ;; chezstro-pfu.2: a form posted to ?_action=name runs it first
           (let ([name (form-action-name)])
             (when name
               (set-box! (current-action-result) (cons name (run-action (project-actions p) name (project-dev? p))))))
           (render-route p route params req))
         rematch)]))

  ;; chezstro-pfu.2
  ;; POST <base>_actions/name: the action's result as JSON, through the
  ;; middleware like a page.
  (define (render-action p name req)
    (handle-request p req '("actions.ss") '()
      (lambda () (action-json-response (run-action (project-actions p) name (project-dev? p))))
      #f))

;; chezstro-pfu.4
  ;; GET <base>_server-islands/Name?p=token: the component's HTML, through
  ;; the middleware like a page. 400 for a token this server didn't make,
  ;; 404 for an unknown component. Not cached unless the component says so.
  (define (render-server-island p name req)
    (handle-request p req '("components") '()
      (lambda ()
        (let* ([token (request-query "p")]
               [props (and token (server-island-props name token))])
          (cond
            [(not (lookup-component (string->symbol name)))
             (response "no such server island" 404 '(("Content-Type" . "text/plain; charset=utf-8")))]
            [(not props)
             (response "bad server island props" 400 '(("Content-Type" . "text/plain; charset=utf-8")))]
            [else
             (let ([islands (make-hashtable string-hash string=?)]
                   [styles (make-style-collector)])
               (parameterize ([page-islands islands] [page-styles styles]
                              ;; chezstro-ui2.14: its React islands' ids apart from the page's
                              ;; (i, its place on the page; the token if there's none)
                              [island-prefix-base
                               (let ([i (request-query "i")])
                                 (string-append "s" (if (and i (> (string-length i) 0) (< (string-length i) 40)
                                                             (for-all (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (char=? c #\-)))
                                                                      (string->list i)))
                                                        i
                                                        (string-append (string-downcase (number->string (string-hash token) 36)) "-"))))])
                 (with-component-scope
                   (lambda ()
                     (let* ([out (sxml->html (expand-sxml `(,(string->symbol name) (@ ,@(map (lambda (p) (list (car p) (cdr p))) props)))))]
                            [css (collected-styles styles)]
                            [out (string-append
                                   (styles-html css)   ; chezstro-ui2.3, chezstro-l56
                                   (if (> (hashtable-size islands) 0)
                                       (format "<script type=\"module\" src=\"~a\"></script>"
                                               (path-join (config-ref 'base "/") "_chezstro/islands.js"))
                                       "")
                                   out)])
                       ;; headers the component or middleware set replace these
                       (response out 200 '(("Cache-Control" . "private, no-store")
                                           ("Content-Type" . "text/html; charset=utf-8"))))))))])))
      #f))

;; chezstro-ui2.12
  ;; The Container API's two renders (see container.sls). A component, with
  ;; props (an alist) and children, in a request's context -> its HTML, with
  ;; the styles it noted (and the islands script, if it has islands) first.
  (define (render-component-in p name props children req)
    (unless (lookup-component-in p name)
      (fail "render-component: no component ~a (components: ~a)" name
            (string-join (map symbol->string (vector->list (hashtable-keys (project-components p)))) ", ")))
    (let ([res (handle-request p req '("components") '()
                 (lambda ()
                   (let ([islands (make-hashtable string-hash string=?)] [styles (make-style-collector)])
                     (parameterize ([page-islands islands] [page-styles styles]
                                    [current-page (make-page-info (src-path "components") (request-path* req) '() '())])
                       (with-component-scope
                         (lambda ()
                           (let* ([out (sxml->html (expand-sxml `(,name (@ ,@(map (lambda (p) (list (car p) (cdr p))) props)) ,@children)))]
                                  [css (collected-styles styles)])
                             (response (string-append
                                         (styles-html css)   ; chezstro-l56
                                         (if (> (hashtable-size islands) 0)
                                             (format "<script type=\"module\" src=\"~a\"></script>"
                                                     (path-join (config-ref 'base "/") "_chezstro/islands.js"))
                                             "")
                                         out)
                                       200 '(("Content-Type" . "text/html; charset=utf-8")))))))))
                 #f)])
      res))
  (define (lookup-component-in p name) (hashtable-ref (project-components p) name #f))
  ;; A page or endpoint for a request, with middleware -> response. Routes
  ;; are tried in the server's order: an on-demand one renders for the
  ;; request (rematch: as render-on-demand's, for rewrites); a prerendered one
  ;; as the build writes it, for one of its get-static-paths (or the next
  ;; route is tried), with its static params and props. mime: path -> type.
  (define (render-path-in p req rematch mime)
    (with-project p
      (lambda ()
        (let* ([path (request-path* req)]
               [fmt (let ([f (config-ref 'format 'directory)]) (if (string? f) (string->symbol f) f))]
               [pages-dir (src-path "pages")]
               [routes (sort-routes-for-matching (discover-routes pages-dir))]
               [on-demand? (lambda (r) (exists (lambda (o) (string=? (route-file o) (route-file r))) (project-on-demand p)))]
               ;; the URL as asked, with a / added in directory format, or a
               ;; static page's own URL (/404.html)
               [match (lambda (r)
                        (or (route-match r path fmt)
                            (and (eq? fmt 'directory) (not (string-suffix? "/" path))
                                 (not (eq? (route-kind r) 'endpoint))
                                 (route-match r (string-append path "/") fmt))
                            ;; file format answers without .html, as the server does
                            (and (eq? fmt 'file) (not (string=? path "/")) (not (string-suffix? ".html" path))
                                 (not (eq? (route-kind r) 'endpoint))
                                 (route-match r (string-append (if (string-suffix? "/" path) (substring path 0 (- (string-length path) 1)) path) ".html") fmt))
                            (and (not (route-dynamic? r))
                                 (string=? path (route-url r '() fmt))
                                 '())))])
          ;; the server's order: a built file first, then on-demand routes
          (let loop ([rs (append (filter (lambda (r) (not (on-demand? r))) routes) (filter on-demand? routes))])
            (if (null? rs)
                (fail "render-page: no page for ~a" path)
                (let* ([r (car rs)] [ps (match r)])
                  (cond
                    [(not ps) (loop (cdr rs))]
                    [(on-demand? r) (render-on-demand p r ps req rematch)]
                    [else
                     (let* ([file (path-join pages-dir (route-file r))]
                            [hit (if (route-dynamic? r)
                                     (let ([want (route-url r ps fmt)])
                                       (find (lambda (sp) (string=? (route-url r (alist-ref sp 'params) fmt) want))
                                             (with-file-context file
                                               (lambda () (route-static-paths r (read-forms file) (project-base-env p))))))
                                     '((params) (props)))])
                       (if (not hit)
                           (loop (cdr rs))
                           (let* ([params (alist-ref hit 'params '())] [props (alist-ref hit 'props '())]
                                  [url (route-url r params fmt)]
                                  [out-rel (route-output-path r params fmt)]
                                  [content (with-file-context file
                                             (lambda ()
                                               ;; no request, as in a build (a rewrite renders in one)
                                               (parameterize ([current-request #f])
                                               (let-values ([(c islands)
                                                             (prerender-route p r file
                                                                              (and (memq (route-kind r) '(page endpoint)) (route-runner p r file))
                                                                              params props url)])
                                                 c))))]
                                  ;; chezstro-x8u: as emit! does
                                  [content (if (and (string? content) (string-suffix? ".html" out-rel))
                                               (fold-left (lambda (html np)
                                                            (let ([x (run-hook np html url)])
                                                              (unless (string? x) (fail "integration ~a: transform-html must return a string" (car np)))
                                                              x))
                                                          content (integration-procs (project-integrations p) 'transform-html))
                                               content)])
                             (response content 200
                                       (list (cons "Content-Type"
                                                   (if (string-suffix? ".html" out-rel) "text/html; charset=utf-8" (mime out-rel))))))))]))))))))

  ;; chezstro-ui2.12: the project, its output going to dir instead
  (define (project-with-out-dir p dir)
    (make-project (project-root p) (project-config p) (project-dev? p) dir (project-integrations p) (project-base-env p)
                  (project-evaluator p) (project-md-transforms p) (project-highlight? p) (project-on-demand p)
                  (project-middleware p) (project-actions p) (project-components p) (project-runners p) (project-env p)))

  ;; The context of one request: response state, locals, session, action
  ;; result, middleware. page: thunk -> response. file: parts under src/.
  (define (handle-request p req file params page rematch)
       (with-project p
         (lambda ()
           (let* ([state (make-response-state)]
                  [snap #f]   ; (status . headers) when next was first called
                  ;; status is cleared at the snapshot, so any set-status! after counts
                  [snap! (lambda () (unless snap
                                      (set! snap (cons (response-state-status state) (response-state-headers state)))
                                      (response-state-status-set! state #f)))])
             (parameterize ([current-request req] [current-response-state state] [current-locals (make-locals)]
                            [current-session (make-session-slot)]   ; chezstro-pfu.3
                            [current-action-result (box #f)]   ; chezstro-pfu.2
                            [aead-random-nonce? #t]   ; chezstro-pfu.4: per-request tokens are random
                            [current-page (make-page-info (apply src-path file) (request-path* req) params '())])
               (let ([res (run-middleware (project-middleware p)
                                          (lambda () (snap!) (page))
                                          (and rematch
                                               (lambda (target)
                                                 (unless (string-prefix? "/" target)
                                                   (error 'next "a rewrite target is a path starting with /" target))
                                                 (snap!)
                                                 (let ([m (rematch target)])
                                                   (if (response? m)
                                                       m
                                                       (let* ([raw (request-raw-path req)]
                                                              [q (string-index raw #\?)]
                                                              ;; the original query stays unless the target has one
                                                              [raw2 (if (or (string-index target #\?) (not q))
                                                                        target
                                                                        (string-append target (substring raw q (string-length raw))))])
                                                         (render-route p (car m) (cadr m)
                                                                       (make-request (request-method* req) (caddr m) raw2
                                                                                     (request-headers* req) (request-body-bytes req)))))))))])
                 (let* ([final (response-state-headers state)]
                        [status (response-state-status state)])
                   (stream-in-context p   ; chezstro-2tg.8
                   (session-finish   ; chezstro-pfu.3
                   (if (not snap)
                       (apply-state res status final #t)
                       ;; set-header! keeps untouched pairs, so eq? tells before from after
                       (let* ([before (filter (lambda (h) (memq h (cdr snap))) final)]
                              [after (filter (lambda (h) (not (memq h (cdr snap)))) final)]
                              [res (apply-state res (and (car snap) (= (response-status res) 200) (car snap)) before #f)])
                         (apply-state res status after #t))))))))))))

;; chezstro-2tg.8
  ;; A stream's producer runs after the request is answered, on the
  ;; server's side; give it this request's context back: the project, the
  ;; request, locals, the session (read only) and components for SXML.
  ;; Headers and cookies are sealed: they already went out.
  (define (stream-in-context p res)
    (if (not (stream-body? (response-body res)))
        res
        (let ([req (current-request)] [locals (current-locals)] [page (current-page)]
              [sess (current-session)] [action (current-action-result)]
              [islands (page-islands)])   ; chezstro-ui2.14
          (seal-session! sess)
          (wrap-stream res
            (lambda (proc)
              (lambda (send)
                (with-project p
                  (lambda ()
                    (parameterize ([current-request req] [current-locals locals] [current-page page]
                                   [current-session sess] [current-action-result action]
                                   [current-response-state headers-sent] [aead-random-nonce? #t]
                                   [page-styles #f]   ; components keep their styles inline
                                   [page-islands islands])   ; chezstro-ui2.14: useId prefixes go on counting
                      (with-component-scope
                        (lambda ()
                          (proc (lambda (x)
                                  (send (cond
                                          [(or (string? x) (bytevector? x)) x]
                                          [(and (pair? x) (symbol? (car x))) (sxml->html (expand-sxml x))]
                                          [else (error 'send "send takes a string, a bytevector or an SXML element" x)])))))))))))))))

  ;; res with headers set (and status, unless #f). Set-Cookie always adds;
  ;; another header replaces res's (over? #t) or fills a gap (#f).
  (define (apply-state res status set over?)
    (let* ([own (response-headers res)]
           [has? (lambda (hs name) (exists (lambda (h) (string-ci=? (car h) name)) hs))])
      (response (response-body res)
                (or status (response-status res))
                (if over?
                    (append (filter (lambda (h) (or (string-ci=? (car h) "set-cookie") (not (has? set (car h))))) own) set)
                    (append (filter (lambda (h) (or (string-ci=? (car h) "set-cookie") (not (has? own (car h))))) set) own)))))

  ;; One route rendered for req, in its own response state. -> response
  ;; carrying everything the page set, with a Content-Type.
  (define (render-route p route params req)
    (let* ([file (path-join (src-path "pages") (route-file route))]
           [url (request-path* req)]
           [islands (make-hashtable string-hash string=?)]
           [styles (make-style-collector)]
           [state (make-response-state)]
           [html? (or (not (eq? (route-kind route) 'endpoint))
                      (string-suffix? ".html.ss" (route-file route))
                      (string-suffix? ".htm.ss" (route-file route)))])
      (with-file-context file
        (lambda ()
          (parameterize ([current-page (make-page-info file url params '())]                        
                         [page-islands islands] [page-styles styles]
                         [current-request req] [current-response-state state])
            (with-component-scope
              (lambda ()
                (let* ([value ((route-runner p route file) params '() url)]   ; chezstro-pfu.7.4
                       [res (if (response? value)
                                ;; chezstro-hxn: keep cookies/headers set before returning
                                (apply-state value #f (response-state-headers state) #f)
                                (let* ([out (render-page-value value route)]
                                       [out (if (and html? (string? out))
                                                (fold-left (lambda (html np)
                                                             (let ([r (run-hook np html url)])
                                                               (unless (string? r) (fail "integration ~a: transform-html must return a string" (car np)))
                                                               r))
                                                           (finish-html out (> (hashtable-size islands) 0) (collected-styles styles))
                                                           (integration-procs (project-integrations p) 'transform-html))
                                                out)])
                                  (response out (or (response-state-status state) 200) (response-state-headers state))))])
                  ;; an empty response the page returned (a redirect) gets
                  ;; text/plain from the server
                  (if (or (exists (lambda (h) (string-ci=? (car h) "content-type")) (response-headers res))
                          (and (response? value) (equal? (response-body res) "")))
                      res
                      (response (response-body res) (response-status res)
                                (cons (cons "Content-Type"
                                            (cond [(eq? (route-kind route) 'page) "text/html; charset=utf-8"]
                                                  [html? "text/html; charset=utf-8"]
                                                  [else (mime-type url)]))
                                      (response-headers res))))))))))))

  ;; chezstro-pfu.1
  ;; src/middleware.ss, evaluated once in its own copy of the project
  ;; environment. -> its on-request procedure, or #f without the file.
  (define (load-middleware base-env)
    (let ([file (src-path "middleware.ss")])
      (and (file-exists? file)
           (with-file-context file
             (lambda ()
               (let ([env (copy-environment base-env #t)])
                 (eval-forms (read-forms file) env)
                 (let ([mw (guard (c [#t #f]) (eval 'on-request env))])
                   (unless (procedure? mw)
                     (fail "define on-request, e.g. (define (on-request next) (next))"))
                   mw)))))))

  ;; chezstro-pfu.2
  ;; import { actions } from "/_chezstro/actions.js"
  ;; const { data, error } = await actions.subscribe({ email })   // or a FormData
  (define (actions-js base)
    (string-append
"// Generated by chezstro. Calls the actions in src/actions.ss.
const endpoint = " (json->string base) " + \"_actions/\";

async function call(name, input) {
  const form = typeof FormData !== \"undefined\" && input instanceof FormData;
  if (form) {
    for (const [, v] of input) {
      if (typeof v !== \"string\") throw new TypeError(\"actions take text fields; files can't be sent\");
    }
  }
  let res;
  try {
    res = await fetch(endpoint + encodeURIComponent(name), {
      method: \"POST\",
      headers: form ? {} : { \"Content-Type\": \"application/json\" },
      body: form ? new URLSearchParams(input) : JSON.stringify(input ?? {}),
    });
  } catch (e) {
    return { error: { code: \"network-error\", message: String(e), fields: {} } };
  }
  try {
    return await res.json();
  } catch {
    return { error: { code: \"internal-server-error\", message: \"the server did not answer with JSON\", fields: {} } };
  }
}

// actions.name(input) for every action name; not a thenable, and the
// usual object methods stay ordinary.
const reserved = new Set([\"then\", \"toJSON\", \"constructor\", \"toString\", \"valueOf\", \"inspect\"]);
export const actions = new Proxy({}, {
  get: (target, name) =>
    typeof name === \"string\" && /^[A-Za-z0-9_-]+$/.test(name) && !reserved.has(name)
      ? (input) => call(name, input)
      : target[name],
});
"))

  ;; src/actions.ss, evaluated once; its define-action calls fill the table.
  (define (load-actions base-env)
    (let ([file (src-path "actions.ss")])
      (and (file-exists? file)
           (with-file-context file
             (lambda ()
               (let ([t (make-action-table)])
                 (parameterize ([current-actions t])
                   (eval-forms (read-forms file) (copy-environment base-env #t)))
                 t))))))

  ;; Calls middleware mw around page (a thunk returning a response).
  ;; rewrite: path -> response, or #f where rewrites are impossible.
  (define (run-middleware mw page rewrite)
    (if (not mw)
        (page)
        (let ([res (mw (case-lambda
                         [() (page)]
                         [(target)
                          (unless (string? target) (error 'next "a rewrite target is a path string" target))
                          (if rewrite
                              (rewrite target)
                              (error 'next "rewrites only work for pages rendered on demand" target))]))])
          (unless (response? res)
            (fail "src/middleware.ss: on-request must return a response: the value of (next), or one from (response ...) or (redirect ...); got ~s" res))
          res)))

  ;; A prerendered page through the middleware. thunk -> the page's output.
  (define (prerender-with-middleware p file url params props thunk)
    (parameterize ([current-locals (make-locals)] [current-page (make-page-info file url params props)])
      (let ([mw (project-middleware p)])
        (if (not mw)
            (thunk)
            (let ([res (run-middleware mw (lambda () (response (thunk) 200 '())) #f)])
              (when (stream-body? (response-body res))   ; chezstro-2tg.8
                (fail "middleware answered ~a with a streamed response, but this page is prerendered: add (define prerender #f) to render it per request" url))
              (unless (= (response-status res) 200)
                (fail "middleware answered ~a with status ~a, but this page is prerendered: add (define prerender #f) to render it per request, or check (on-demand?) in the middleware"
                      url (response-status res)))
              (response-body res))))))

;; chezstro-ui2.12
  ;; One prerendered route, as the build writes it (before transform-html):
  ;; run is the page's compiled procedure (pages and endpoints).
  ;; -> (values content islands)
  (define (prerender-route p route file run params props url)
    (let ([islands (make-hashtable string-hash string=?)] [styles (make-style-collector)])
      (values
        (case (route-kind route)
          [(html)
           ;; chezstro-pfu.1
           (prerender-with-middleware p file url '() '() (lambda () (finish-html (read-file-string file) #f '())))]
          [(markdown)
           (prerender-with-middleware p file url '() '()
             (lambda ()
               ;; chezstro-u4o: render first, then ask what it used
               (let ([out (parameterize ([page-islands islands] [page-styles styles])
                            (render-markdown-page file url))])
                 (finish-html out (> (hashtable-size islands) 0) (collected-styles styles)))))]
          [else
           ;; chezstro-pfu.1: through the middleware
           (prerender-with-middleware p file url params props
             (lambda ()
               (let ([out (parameterize ([current-page (make-page-info file url params props)]
                                         [page-islands islands]
                                         [page-styles styles])
                            ;; components a page defines stay local to it
                            (with-component-scope
                              (lambda () (render-page-value (run params props url) route))))])
                 (if (and (string? out)
                          (or (not (eq? (route-kind route) 'endpoint))
                              (string-suffix? ".html.ss" (route-file route))
                              (string-suffix? ".htm.ss" (route-file route))))
                     (finish-html out (> (hashtable-size islands) 0) (collected-styles styles))
                     out))))])
        islands)))

  ;; chezstro-pfu.7.4
  ;; A page compiled once into (lambda (params props url) ...), instead of
  ;; evaluating its forms in a fresh copy of the project environment each
  ;; time: in Chez every copy-environment gets slower the more copies were
  ;; made before, so per-request copies made a server slower with every
  ;; request. Pages mix definitions and expressions freely, which a body
  ;; doesn't allow, so an expression before a later definition becomes
  ;; (define <gensym> (begin expr (void))). A page keeps the old way when
  ;; the body can't express it (a macro that expands to a definition), when
  ;; it defines a name that is already bound (params, props, url or a
  ;; component: on the top level `(define url (f url))` reads the old url,
  ;; in a body the new, still unset one), or when it set!s a variable of the
  ;; project's environment (each render had its own copy of it).
  (define definition-heads
    '(define define-syntax define-record-type define-values define-component
      define-enumeration define-condition-type define-property define-ftype))

  (define (definition-form? f) (and (pair? f) (memq (car f) definition-heads) #t))

  (define (page-lambda forms)
    (let* ([rev (reverse forms)]
           [last (car rev)]
           [init (reverse (cdr rev))])
      `(lambda (params props url)
         ,@(map (lambda (f) (if (definition-form? f) f `(define ,(gensym) (begin ,f (void))))) init)
         ,@(if (definition-form? last) (list last '(void)) (list last)))))

  ;; -> (lambda (params props url) value)
  (define (defined-names f)
    (if (pair? f)
        (case (car f)
          [(define define-syntax define-component)
           (if (pair? (cdr f))
               (let ([h (cadr f)]) (let loop ([h h]) (cond [(symbol? h) (list h)] [(pair? h) (loop (car h))] [else '()])))
               '())]
          [(define-values) (if (pair? (cdr f)) (let loop ([v (cadr f)]) (cond [(symbol? v) (list v)] [(pair? v) (append (loop (car v)) (loop (cdr v)))] [else '()])) '())]
          [(begin) (if (list? f) (apply append (map defined-names (cdr f))) '())]
          ;; record types, enumerations, ftypes...: names they make up
          ;; (make-point, point-x) aren't all written out, so every symbol
          ;; in the form, plus those for a record, counts
          [(define-record-type define-enumeration define-condition-type define-property define-ftype)
           (let ([syms (let loop ([x (cdr f)]) (cond [(symbol? x) (list x)] [(pair? x) (append (loop (car x)) (loop (cdr x)))] [else '()]))])
             (if (and (eq? (car f) 'define-record-type) (pair? (cdr f)))
                 (let ([rn (let ([h (cadr f)]) (if (pair? h) (car h) h))])
                   (if (symbol? rn)
                       (let ([n (symbol->string rn)])
                         (append syms
                                 (list (string->symbol (string-append "make-" n)) (string->symbol (string-append n "?")))
                                 (map (lambda (s) (string->symbol (string-append n "-" (symbol->string s)))) syms)
                                 (map (lambda (s) (string->symbol (string-append n "-" (symbol->string s) "-set!"))) syms)))
                       syms))
                 syms))]
          [else '()])
        '()))

  (define (tree-has? x sym)
    (cond [(eq? x sym) #t]
          [(pair? x) (or (tree-has? (car x) sym) (tree-has? (cdr x) sym))]
          [(vector? x) (exists (lambda (e) (tree-has? e sym)) (vector->list x))]
          [else #f]))

  (define (compilable? base-env forms lam)
    (and (not (exists (lambda (n) (or (memq n '(params props url)) (top-level-bound? n base-env)))
                      (apply append (map defined-names forms))))
         (not (tree-has? (expand lam base-env) '$set-top-level-value!))))

  (define (page-runner base-env forms)
    (let ([compiled (and (pair? forms)
                         (guard (c [#t #f])
                           (let ([lam (page-lambda forms)])
                             (and (compilable? base-env forms lam) (eval lam base-env)))))])
      (or compiled
          (lambda (params props url)
            (let ([env (copy-environment base-env #t)])
              (eval `(define params ',params) env)
              (eval `(define props ',props) env)
              (eval `(define url ,url) env)
              (eval-forms forms env))))))

  ;; An on-demand route's runner, compiled on first use and kept by the project.
  (define runners-lock (make-mutex))
  (define (route-runner p route file)
    (or (with-mutex runners-lock (hashtable-ref (project-runners p) (route-file route) #f))
        (let ([run (page-runner (project-base-env p) (read-forms file))])
          (with-mutex runners-lock (hashtable-set! (project-runners p) (route-file route) run))
          run)))

  (define (scan-on-demand-routes pages-dir env)
    (sort-routes-for-matching
      (filter (lambda (r)
                (and (memq (route-kind r) '(page endpoint))
                     ;; chezstro-hxn: error pages are always files the server can send
                     (not (member (route-segments r) '(("404") ("500"))))
                     (let ([file (path-join pages-dir (route-file r))])
                       (with-file-context file (lambda () (on-demand-page? (read-forms file) env))))))
              (discover-routes pages-dir))))

  (define (fail fmt . args)
    (raise (condition (make-error) (make-who-condition 'chezstro)
                      (make-message-condition (apply format fmt args)))))

  ;; chezstro-pfu.5
  ;; Fails naming each secret whose value (as written, HTML-escaped,
  ;; JSON-escaped or percent-encoded) is in a built file. Every file is read
  ;; except known binary types and the never-served _server/.
  (define binary-extensions
    '("png" "jpg" "jpeg" "gif" "webp" "avif" "ico" "bmp" "tif" "tiff" "woff" "woff2" "ttf" "otf" "eot"
      "mp4" "webm" "mov" "mp3" "wav" "ogg" "flac" "pdf" "zip" "gz" "br" "zst" "wasm"))

  (define (secret-forms v)
    ;; the forms chezstro's own serializer writes: text and attribute values
    (let ([html (html-escape v)] [attr (attr-escape v)]
          [json (let ([j (json->string v)]) (substring j 1 (- (string-length j) 1)))])
      (fold-left (lambda (acc f) (if (member f acc) acc (cons f acc))) '() (list v html attr json (url-encode v)))))

  ;; substring search without allocating (built sites can be large)
  (define (has-substring? text needle)
    (let ([n (string-length text)] [m (string-length needle)])
      (and (> m 0)
           (let ([c0 (string-ref needle 0)])
             (let loop ([i 0])
               (cond
                 [(> (+ i m) n) #f]
                 [(and (char=? (string-ref text i) c0)
                       (let cmp ([k 1]) (or (= k m) (and (char=? (string-ref text (+ i k)) (string-ref needle k)) (cmp (+ k 1))))))
                  #t]
                 [else (loop (+ i 1))]))))))

  (define (check-secret-leaks! out-dir secrets)
    (when (pair? secrets)
      (let* ([forms (map (lambda (s) (cons (car s) (secret-forms (cdr s)))) secrets)]
             [hits (fold-left
                     (lambda (acc rel)
                       (if (or (string-prefix? "_server/" rel)
                               (member (string-downcase (path-extension rel)) binary-extensions))
                           acc
                           (let ([text (guard (c [#t #f]) (read-file-string (path-join out-dir rel)))])
                             (if (string? text)
                                 (append acc (map (lambda (f) (format "~a in ~a" (car f) rel))
                                                  (filter (lambda (f) (exists (lambda (v) (has-substring? text v)) (cdr f))) forms)))
                                 acc))))
                     '() (directory-walk out-dir))])
        (when (pair? hits)
          (fail "secret environment variables are written into the site: ~a. Secrets may be used while building, but not output; declare the variable public if it isn't secret"
                (string-join hits ", "))))))

  (define (load-config root)
    (let ([file (path-join root "chezstro.config.ss")])
      (let ([user (if (file-exists? file)
                      (let ([d (call-with-input-file file read)])
                        (unless (and (list? d) (for-all pair? d))
                          (fail "~a must contain a single alist" file))
                        d)
                      '())])
        (append user (filter (lambda (p) (not (assq (car p) user))) default-config)))))

  ;; ------------------------------------------------------------ evaluation

;; chezstro-2tg.7
  ;; Problems found without rendering: names a page, layout or component
  ;; uses that nothing defines, and props a component doesn't declare.
  ;; -> ((file . message) ...), file relative to the root
  (define (static-problems p)
    (let* ([root (project-root p)]
           [env (project-base-env p)]
           [bound (lambda (s) (top-level-bound? s env))]
           [rel (lambda (f) (let ([r (string-append root "/")]) (if (string-prefix? r f) (substring f (string-length r) (string-length f)) f)))]
           [names #f]   ; every name in env, for suggestions (made on first use)
           [suggest (lambda (s pool)
                      (let* ([s (symbol->string s)]
                             [best (fold-left (lambda (b c)
                                                (let ([d (edit-distance s (symbol->string c))])
                                                  (if (and (<= d (if (<= (string-length s) 4) 1 2)) (or (not b) (< d (car b)))) (cons d c) b)))
                                              #f pool)])
                        (if best (format " (did you mean `~a`?)" (cdr best)) "")))]
           [problems '()]
           [add! (lambda (f fmt . args) (set! problems (cons (cons (rel f) (apply format fmt args)) problems)))])
      ;; One copy for every file: Chez's copy-environment slows with each copy
      ;; made, and expanding a page's lambda changes nothing at top level.
      (define fenv (copy-environment env #t))
      (define prefix (env-prefix fenv))
      ;; forms: what to expand; fallback: tried when that doesn't expand
      ;; (a page with top-level import, say), or #f
      (define (check-file f forms fallback)
        (let-values ([(expanded pfx)
                      (let ([x (guard (c [#t #f]) (expand forms fenv))])
                        (if (or x (not fallback))
                            (values x prefix)
                            ;; top-level forms can define macros: their own copy,
                            ;; so nothing leaks into the files after
                            (let ([own (copy-environment env #t)])
                              (values (guard (c [#t #f]) (expand fallback own)) (env-prefix own)))))])
          (when expanded
            (for-each (lambda (s)
                        (unless names (set! names (environment-symbols env)))
                        (add! f "`~a` isn't defined~a" s (suggest s names)))
                      (unbound-references expanded bound pfx))))
        (check-props f forms))
      ;; components the file defines itself (they shadow the project's, and a
      ;; component's own name in its output is the plain element)
      (define (local-components forms)
        (let walk ([x forms] [acc '()])
          (cond [(not (pair? x)) acc]
                [(and (eq? (car x) 'define-component) (pair? (cdr x)) (pair? (cadr x)) (symbol? (car (cadr x))))
                 (walk (cddr x) (cons (car (cadr x)) acc))]
                [else (walk (cdr x) (walk (car x) acc))])))
      (define (check-props f forms)
        (define locals (local-components forms))
        (let walk ([x forms])
          (when (pair? x)
            (when (and (symbol? (car x)) (not (memq (car x) locals))
                       (pair? (cdr x)) (pair? (cadr x)) (eq? (car (cadr x)) '@) (list? (cadr x)))
              (let* ([proc (hashtable-ref (project-components p) (car x) #f)]
                     [info (and proc (component-fields proc))])
                (when (and info (not (cdr info)))
                  (for-each (lambda (a)
                              ;; ,attr and ,@attrs can be anything
                              (when (and (pair? a) (symbol? (car a)) (not (memq (car a) '(unquote unquote-splicing)))
                                         (not (memq (car a) (car info))) (not (eq? (car a) 'slot)))
                                (add! f "~a has no prop `~a`~a (its props: ~a)" (car x) (car a) (suggest (car a) (car info))
                                      (if (null? (car info)) "none" (string-join (map symbol->string (car info)) " ")))))
                            (cdr (cadr x))))))
            (walk (car x))
            (walk (cdr x)))))
      ;; files the build reads: no _drafts/, no .#editor files
      (define (source? r)
        (and (string-suffix? ".ss" r)
             (not (exists (lambda (seg) (or (string-prefix? "_" seg) (string-prefix? "." seg))) (path-split-segments r)))))
      ;; pages, as build compiles them
      (let ([pages (src-path "pages")])
        (when (file-directory? pages)
          (for-each (lambda (r)
                      (let ([f (path-join pages r)])
                        (when (source? r)
                          (let ([forms (guard (c [#t #f]) (read-forms f))])
                            (when (pair? forms) (check-file f (page-lambda forms) `(begin ,@forms)))))))
                    (sort string<? (directory-walk pages)))))
      ;; components and layouts: top-level forms
      (for-each (lambda (d)
                  (let ([dir (src-path d)])
                    (when (file-directory? dir)
                      (for-each (lambda (r)
                                  (when (source? r)
                                    (let* ([f (path-join dir r)] [forms (guard (c [#t #f]) (read-forms f))])
                                      (when (pair? forms) (check-file f `(begin ,@forms) #f)))))
                                (sort string<? (directory-walk dir))))))
                '("components" "layouts"))
      (reverse problems)))

  ;; symbols the expanded code reads from the top level that bound? says aren't there
  ;; In a copied environment, top-level names expand to gensyms whose unique
  ;; name starts with the environment's own prefix; a library's internal
  ;; bindings carry the library's. -> the prefix, or #f
  (define (env-prefix env)
    (guard (c [#t #f])
      (let ([x (expand 'chezstro-env-probe env)])
        (let ([s (quoted-symbol (and (pair? x) (pair? (cdr x)) (cadr x)))])
          (and s (gensym? s) (prefix-of s))))))
  (define (prefix-of g)
    (let* ([u (gensym->unique-string g)] [i (let loop ([i 0]) (cond [(= i (string-length u)) #f] [(char=? (string-ref u i) #\:) i] [else (loop (+ i 1))]))])
      (and i (substring u 0 i))))

  (define (unbound-references x bound prefix)
    (let ([defined '()] [refs '()]
          ;; the name the file wrote, or #f for a library's own binding
          [name (lambda (s) (cond [(not (gensym? s)) s]
                                  [(and prefix (equal? (prefix-of s) prefix)) (string->symbol (symbol->string s))]
                                  [else #f]))])
      (let walk ([x x])
        (when (pair? x)
          (let ([h (car x)])
            (cond
              [(eq? h 'quote) (void)]
              [(and (top-level-op? h '$top-level-value) (pair? (cdr x)) (quoted-symbol (cadr x)))
               => (lambda (s) (let ([n (name s)]) (when n (set! refs (cons n refs)))))]
              [(and (or (top-level-op? h '$set-top-level-value!) (top-level-op? h 'define-top-level-value))
                    (pair? (cdr x)) (quoted-symbol (cadr x)))
               => (lambda (s) (let ([n (name s)]) (when n (set! defined (cons n defined)))) (walk (cddr x)))]
              [else (walk h) (walk (cdr x))]))))
      (let loop ([rs (reverse refs)] [seen '()] [out '()])
        (cond [(null? rs) (reverse out)]
              [(or (memq (car rs) seen) (memq (car rs) defined) (bound (car rs))) (loop (cdr rs) seen out)]
              [else (loop (cdr rs) (cons (car rs) seen) (cons (car rs) out))]))))

  ;; `name` or (#%$primitive n name) as expand writes it
  (define (top-level-op? h name)
    (or (eq? h name)
        (and (pair? h) (eq? (car h) '$primitive) (pair? (cdr h)) (eq? (car (last-pair h)) name))))
  (define (quoted-symbol x) (and (pair? x) (eq? (car x) 'quote) (pair? (cdr x)) (symbol? (cadr x)) (cadr x)))

  (define (edit-distance a b)
    (let* ([n (string-length a)] [m (string-length b)])
      (if (> (abs (- n m)) 2)
          99
          (let ([row (make-vector (+ m 1) 0)])
            (do ([j 0 (+ j 1)]) ((> j m)) (vector-set! row j j))
            (do ([i 1 (+ i 1)]) ((> i n) (vector-ref row m))
              (let loop ([j 1] [diag (vector-ref row 0)])
                (vector-set! row 0 i)
                (when (<= j m)
                  (let ([up (vector-ref row j)])
                    (vector-set! row j (min (+ up 1) (+ (vector-ref row (- j 1)) 1)
                                            (+ diag (if (char=? (string-ref a (- i 1)) (string-ref b (- j 1))) 0 1))))
                    (loop (+ j 1) up)))))))))

  (define (read-forms file)
    (call-with-port (open-input-file file)
      (lambda (p)
        (let loop ([acc '()])
          (let ([d (read p)])
            (if (eof-object? d) (reverse acc) (loop (cons d acc))))))))

  (define (with-file-context file thunk)
    (guard (c [#t (fail "~a\n  ~a" file (string-replace-all (condition->string c) "\n" "\n  "))])
      (thunk)))

  (define (eval-forms forms env)
    (let loop ([forms forms] [last (void)])
      (if (null? forms) last (loop (cdr forms) (eval (car forms) env)))))

  (define (fresh-base-env)
    (copy-environment (environment '(chezscheme) '(chezstro api)) #t))

  (define (load-source-dir env dir)
    (for-each (lambda (rel)
                (when (string-suffix? ".ss" rel)
                  (let ([file (path-join dir rel)])
                    (with-file-context file (lambda () (eval-forms (read-forms file) env))))))
              (directory-walk dir)))

  (define (route-format)
    (let ([f (config-ref 'format 'directory)]) (if (string? f) (string->symbol f) f)))

  (define (static-paths-form? form)
    (and (pair? form) (eq? (car form) 'define) (pair? (cdr form))
         (or (eq? (cadr form) 'get-static-paths)
             (and (pair? (cadr form)) (eq? (car (cadr form)) 'get-static-paths)))))

  (define (route-static-paths route forms base-env)
    (if (not (route-dynamic? route))
        (list '((params) (props)))
        (let ([form (find static-paths-form? forms)])
          (unless form (fail "dynamic route needs (define (get-static-paths) ...)"))
          (let* ([env (copy-environment base-env #t)]
                 [_ (eval form env)]
                 [paths (parameterize ([current-route
                                        (cons (route-file route)
                                              (lambda (params) (route-url route params (route-format))))])
                          (with-component-scope (lambda () ((eval 'get-static-paths env)))))])
            (unless (list? paths) (fail "get-static-paths must return a list"))
            (map (lambda (p)
                   (let ([params (alist-ref p 'params)])
                     (unless (and (list? params) (for-all pair? params))
                       (fail "each static path needs (params (name . value) ...), got ~s" p))
                     (list (cons 'params params) (cons 'props (alist-ref p 'props '())))))
                 paths)))))

  ;; ------------------------------------------------------------ rendering

  ;; Before </head>; failing that, right after a leading doctype (the
  ;; parser then places it in the implied head), so the doctype stays first.
  (define (inject-before-head-close html snippet)
    (let ([i (ci-search html "</head>" 0)])   ; chezstro-ui2.8: any case; the doctype stays first
      (cond
        [i (string-append (substring html 0 i) snippet (substring html i (string-length html)))]
        [(and (ci-search html "<!doctype" 0) (= (ci-search html "<!doctype" 0) 0) (string-index html #\>))
         => (lambda (gt) (string-append (substring html 0 (+ gt 1)) snippet (substring html (+ gt 1) (string-length html))))]
        [else (string-append snippet html)])))

  ;; "</style" in any letter case would end the element early.
  (define (escape-style-close css)
    (begin   ; chezstro-ui2.8: no downcased copy, whose indexes can differ
      (let loop ([start 0] [acc '()])
        (let ([i (ci-search css "</style" start)])
          (if i
              (loop (+ i 2) (cons "<\\/" (cons (substring css start i) acc)))
              (apply string-append (reverse (cons (substring css start (string-length css)) acc))))))))

  ;; chezstro-apz: (import-map . (("react" . "https://esm.sh/react@19") ...))
  ;; -> <script type="importmap">, or #f when not configured.
  (define (import-map-script)
    (let ([m (config-ref 'import-map '())])
      (unless (and (list? m) (for-all (lambda (p) (and (pair? p) (or (string? (car p)) (symbol? (car p))) (string? (cdr p)))) m))
        (fail "import-map must be an alist of (\"package\" . \"url\")"))
      (and (pair? m)
           (string-append
             "<script type=\"importmap\">"
             (string-replace-all
               (json->string `((imports . ,(map (lambda (p) (cons (if (symbol? (car p)) (car p) (string->symbol (car p))) (cdr p))) m))))
               "<" "\\u003c")
             "</script>"))))

  ;; Right after <head ...> (an import map must precede module scripts).
  ;; chezstro-ui2.8: <head> in any case, and after a <meta charset> that
  ;; opens it (the charset belongs in the first 1024 bytes)
  (define (inject-after-head-open html snippet)
    (let* ([n (string-length html)]
           [i (ci-search html "<head" 0)])
      (if (and i (< (+ i 5) n) (or (char=? (string-ref html (+ i 5)) #\>) (char-whitespace? (string-ref html (+ i 5)))))
          (let ([gt (string-index-from html #\> i)])
            (if gt
                (let* ([k (let ws ([k (+ gt 1)]) (if (and (< k n) (char-whitespace? (string-ref html k))) (ws (+ k 1)) k))]
                       [at (or (and (ci-search html "<meta charset" k) (= (ci-search html "<meta charset" k) k)
                                    (let ([e (string-index-from html #\> k)]) (and e (+ e 1))))
                               (+ gt 1))])
                  (string-append (substring html 0 at) snippet (substring html at n)))
                (inject-before-head-close html snippet)))
          (inject-before-head-close html snippet))))
  ;; chezstro-ui2.8: s in html from i, letter case aside -> index or #f
  (define (ci-search html s from)
    (let ([n (string-length html)] [m (string-length s)])
      (let loop ([i from])
        (cond [(> (+ i m) n) #f]
              [(let cmp ([k 0]) (or (= k m) (and (char=? (char-downcase (string-ref html (+ i k))) (char-downcase (string-ref s k))) (cmp (+ k 1))))) i]
              [else (loop (+ i 1))]))))

;; chezstro-2tg.4: the dev toolbar and what it says about this page
  (define (dev-toolbar-snippet)
    (if (not (config-ref 'dev-toolbar #t))
        ""
        (let* ([page (current-page)]
               [file (and page (page-info-file page))]
               [rel (and (string? file)
                         (let ([root (string-append (current-root) "/")])
                           (if (string-prefix? root file) (substring file (string-length root) (string-length file)) file)))]
               [info (json->string `((file . ,(or rel 'null)) (onDemand . ,(if (current-request) #t #f)) (base . ,(config-ref 'base "/"))
                                     ;; chezstro-ui2.9: integrations' apps
                                     (apps . ,(list->vector
                                                (map (lambda (na)
                                                       (let ([a (cdr na)])
                                                         `((id . ,(cdr (assq 'id a))) (name . ,(cdr (assq 'name a)))
                                                           (icon . ,(let ([i (assq 'icon a)]) (if i (cdr i) "")))
                                                           (file . ,(path-last (cdr (assq 'entry a)))))))
                                                     (toolbar-apps))))))])
          (string-append "<script>window.__chezstroDev=" (string-replace-all info "</" "<\\/") ";"
                         dev-toolbar-js "</script>"))))

  ;; chezstro-ui2.3: a page's <style> text, minified in builds
;; chezstro-l56
  ;; Hoisted styles as <style> elements: the plain CSS in one, and each
  ;; (id . css) entry in its own with that id (a hydrating Svelte island
  ;; looks for its CSS by id, and adds it again if it's missing).
  (define (styles-html css)
    (let ([plain (filter string? css)])
      (apply string-append
             (if (null? plain) "" (string-append "<style>" (style-text plain) "</style>"))
             (map (lambda (e) (string-append "<style id=\"" (car e) "\">" (style-text (list (cdr e))) "</style>"))
                  (filter pair? css)))))

  (define (style-text css)
    (let ([s (string-join css "\n")])
      (escape-style-close (if (minify-output?) (minify-css s) s))))

;; chezstro-ui2.6
  ;; (prefetch . #t), or ((prefetch-all . #t) (default-strategy . "viewport")):
  ;; -> (strategy . all?), or #f when off
  (define prefetch-strategies '("hover" "tap" "viewport" "load"))
  (define (prefetch-setting)
    (let ([p (config-ref 'prefetch #f)])
      (cond
        [(not p) #f]
        [(eq? p #t) (cons "hover" #f)]
        [(and (list? p) (for-all pair? p))
         (for-each (lambda (e) (unless (memq (car e) '(prefetch-all default-strategy))
                                 (fail "prefetch: unknown key ~a (there are prefetch-all and default-strategy)" (car e))))
                   p)
         (let ([s (let ([s (alist-ref p 'default-strategy "hover")]) (if (symbol? s) (symbol->string s) s))])
           (unless (member s prefetch-strategies)
             (fail "prefetch: default-strategy must be ~a" (string-join prefetch-strategies ", ")))
           (cons s (and (alist-ref p 'prefetch-all #f) #t)))]
        [else (fail "prefetch must be #t or ((prefetch-all . #t) (default-strategy . \"hover\"))")])))

  (define (finish-html html islands? styles)
    (let* ([styles (let ([theme (and (string-contains html "class=\"chz-code") (theme-css (config-ref 'code-theme "ember")))])
                     ;; chezstro-9yf: code theme only on pages with code blocks
                     (if theme (cons theme styles) styles))]
           [html (if (null? styles)
                     html
                     ;; chezstro-7ua: hoisted component styles
                     (inject-before-head-close
                       html
                       (styles-html styles)))]   ; chezstro-ui2.3, chezstro-l56
           [html (if islands?
                     (inject-before-head-close
                       html
                       (format "<script type=\"module\" src=\"~a\"></script>"
                               (path-join (config-ref 'base "/") "_chezstro/islands.js")))
                     html)]
           ;; chezstro-ui2.6: the router, when a page has it, prefetches on hover itself
           [html (let ([p (prefetch-setting)])
                   (if (and p (not (string-contains html "name=\"chezstro-router\"")))
                       (inject-before-head-close
                         html
                         (format "<meta name=\"chezstro-prefetch\" content=\"~a~a\"><script type=\"module\" src=\"~a\"></script>"
                                 (car p) (if (cdr p) " all" "")
                                 (path-join (config-ref 'base "/") "_chezstro/prefetch.js")))
                       html))]
           [html (if (current-dev?)
                     (inject-before-head-close html (string-append "<script>" livereload-js "</script>"
                                                                   (dev-toolbar-snippet)))   ; chezstro-2tg.4
                     html)]
           [html (let ([im (import-map-script)]) (if im (inject-after-head-open html im) html))]  ; chezstro-apz
           ;; chezstro-ui2.8: last, and first in <head>, so it covers everything
           ;; chezstro-88b.4: and WebAssembly for Scheme islands
           [html (let ([c (and (not (current-dev?)) (csp-setting (config-ref 'csp #f)))])
                   (if c (inject-after-head-open html (csp-meta c html (append (import-map-origins) (wasm-script-sources html)))) html))])
      html))

  ;; chezstro-ui2.8: https://esm.sh and the like, which islands load from
  (define (import-map-origins)
    (let ([m (config-ref 'import-map '())])
      (let loop ([ps (if (list? m) m '())] [acc '()])
        (if (null? ps)
            (reverse acc)
            (let* ([u (and (pair? (car ps)) (string? (cdar ps)) (cdar ps))]
                   [o (and u (or (string-prefix? "https://" u) (string-prefix? "http://" u))
                           (let ([e (string-contains u "/" (+ (string-contains u "//") 2))]) (if e (substring u 0 e) u)))])
              (loop (cdr ps) (if (and o (not (member o acc))) (cons o acc) acc)))))))

  (define (render-page-value value route)
    (cond
      ;; chezstro-ecj: a prerendered page or endpoint that returns a response
      ;; becomes a file: its body, when nothing else in it needs a server
      ;; chezstro-2tg.8
      [(and (response? value) (stream-body? (response-body value)))
       (fail "~a returns a streamed response, which needs a server: render it on demand with (define prerender #f)"
             (path-join "src/pages" (route-file route)))]
      [(response? value)
       (let ([extra (filter (lambda (h) (not (string-ci=? (car h) "content-type"))) (response-headers value))])
         (cond
           ;; 404.ss and 500.ss are always files, served with their own status
           [(not (or (= (response-status value) 200)
                     (and (string=? (route-file route) "404.ss") (= (response-status value) 404))
                     (and (string=? (route-file route) "500.ss") (= (response-status value) 500))))
            (fail "~a returns a response with status ~a, which a prerendered file can't send; render it on demand with (define prerender #f)"
                  (route-file route) (response-status value))]
           [(pair? extra)
            (fail "~a returns a response with headers (~a) that a prerendered file can't send; ~a"
                  (route-file route) (string-join (map car extra) ", ")
                  (if (member (route-file route) '("404.ss" "500.ss"))
                      "error pages are always files, so return only the body"
                      "render it on demand with (define prerender #f)"))]
           [else (response-body value)]))]
      [(string? value) value]
      [(bytevector? value) value]
      [(eq? (route-kind route) 'endpoint)
       (let ([file (route-file route)])
         (if (or (string-suffix? ".html.ss" file) (string-suffix? ".htm.ss" file))
             (sxml->html (expand-sxml value))
             (sxml->xml (expand-sxml value))))]
      [else (sxml->html (expand-sxml value))]))

  (define (layout-symbol layout)
    ;; "Base", "BlogPost.ss" or "../layouts/BlogPost.ss" -> BlogPost
    (let* ([name (path-last (if (symbol? layout) (symbol->string layout) layout))]
           [name (if (string-suffix? ".ss" name) (substring name 0 (- (string-length name) 3)) name)])
      (string->symbol name)))

  (define (render-markdown-page file url)
    (let-values ([(fm body) (split-frontmatter (read-file-string file))])
      (let* ([content (call-with-markdown-mode file fm (lambda () (markdown->sxml body)))]   ; chezstro-kzs, chezstro-2tg.6
             [headings (markdown-headings content)]
             [layout (alist-ref fm 'layout)]
             [props (append fm `((frontmatter . ,fm) (headings . ,headings) (url . ,url)))])
        (parameterize ([current-page (make-page-info file url '() props)])
          (if layout
              (let ([sym (layout-symbol layout)])
                (unless (lookup-component sym)
                  (fail "layout ~a not found (define it with define-component in src/layouts/)" sym))
                (sxml->html (expand-sxml `(,sym (@ ,@(map (lambda (p) (list (car p) (cdr p))) props)) ,@content))))
              (sxml->html
                `(html (head (meta (@ (charset "utf-8")))
                             (title ,(alist-ref fm 'title "")))
                       (body ,@(expand-sxml content)))))))))

  ;; ------------------------------------------------------------ build

  ;; The out dir is deleted before each build, so it must be a fresh
  ;; subdirectory of the project that holds no sources.
  (define (safe-out-dir! root out-rel)
    (let ([segs (and (string? out-rel) (path-split-segments (string-trim out-rel)))])
      (when (or (not segs) (null? segs)
                (string-prefix? "/" (string-trim out-rel))
                (exists (lambda (s) (member s '("." ".."))) segs)
                (member (string-downcase (car segs)) '("src" "public" "node_modules" ".git" ".beads"))
                (string-prefix? "." (car segs)))
        (fail "refusing to use out-dir ~s: it must be a subdirectory such as \"dist\" outside src/ and public/" out-rel))
      (let ([dir (path-join root (string-join segs "/"))])
        ;; Only ever delete a directory chezstro itself created (marker file),
        ;; so a typo or case-insensitive filesystem cannot wipe real files.
        (cond
          [(and (file-exists? dir) (not (file-directory? dir)))
           (fail "refusing to use out-dir ~s: it is an existing file" out-rel)]
          [(and (file-directory? dir) (pair? (directory-list dir))
                (not (file-exists? (path-join dir build-marker))))
           (fail "refusing to use out-dir ~s: it exists, is not empty, and was not created by chezstro (delete it yourself if it is safe to)" out-rel)])
        dir)))

  (define build-marker ".chezstro-output")

  ;; chezstro-x8u
  ;; chezstro.config.ss (integrations . ("src/integrations/x.ss" "sitemap")).
  ;; The built-in sitemap is added unless listed or (sitemap . #f).
  (define (load-integrations root)
    (let* ([specs (config-ref 'integrations '())]
           [_ (unless (list? specs) (fail "integrations must be a list of files or built-in names"))]
           [env #f]
           [loaded
            (map (lambda (spec)
                   (cond
                     [(and (string? spec) (string-suffix? ".ss" spec))
                      (let ([file (path-join root spec)])
                        (unless (file-exists? file) (fail "integration file ~a does not exist" spec))
                        (unless env (set! env (fresh-base-env)))
                        (let ([v (with-file-context file (lambda () (eval-forms (read-forms file) env)))])
                          (unless (integration? v)
                            (fail "~a must evaluate to (integration \"name\" 'hook proc ...)" spec))
                          v))]
                     [(or (string? spec) (symbol? spec))
                      (let ([name (if (symbol? spec) (symbol->string spec) spec)])
                        (or (builtin-integration name) (fail "unknown built-in integration ~s" name)))]
                     [else (fail "bad integrations entry ~s" spec)]))
                 specs)])
      (if (and (config-ref 'sitemap #t)
               (not (exists (lambda (i) (string=? (integration-name i) "sitemap")) loaded)))
          (append loaded (list sitemap-integration))
          loaded)))

  ;; chezstro-3kh
  (define (run-config-hooks! integrations)
    (for-each (lambda (np)
                (let ([c (run-hook np (current-config))])
                  (unless (and (list? c) (for-all pair? c))
                    (fail "integration ~a: config hook must return the config alist" (car np)))
                  (current-config c)))
              (integration-procs integrations 'config)))

  ;; Load integrations and run their config hooks. If a hook changed
  ;; `integrations` or `sitemap`, load the list again from the new config
  ;; and run the config hooks of the integrations it added.
  (define (configure-integrations root)
    (let* ([specs (config-ref 'integrations '())]
           [sitemap? (and (config-ref 'sitemap #t) #t)]
           [first (load-integrations root)])
      (run-config-hooks! first)
      (if (and (equal? specs (config-ref 'integrations '())) (eq? sitemap? (and (config-ref 'sitemap #t) #t)))
          first
          (let* ([final (load-integrations root)]
                 [names (map integration-name first)])
            (run-config-hooks! (filter (lambda (i) (not (member (integration-name i) names))) final))
            final))))

  ;; np: (integration-name . proc). Errors name the integration.
  (define (run-hook np . args)
    (guard (c [#t (fail "integration ~a:\n  ~a" (car np) (string-replace-all (condition->string c) "\n" "\n  "))])
      (apply (cdr np) args)))

  ;; chezstro-r4d.6
  ;; ------------------------------------------------------------ standalone server
  ;; (adapter . standalone): <out-dir>/_server/ holds everything `chezstro serve`
  ;; needs (the chezstro libraries, chezstro.config.ss and src/), so the output
  ;; directory deploys on its own to any machine with Chez Scheme 10:
  ;;   sh dist/_server/run [--host h] [--port n]     (or HOST / PORT)
  ;; The servers never serve /_server/.
  (define (adapter)
    (let ([a (config-ref 'adapter #f)])
      (cond [(not a) #f]
            [(memq a '(standalone)) a]
            [(equal? a "standalone") 'standalone]
            [else (fail "unknown adapter ~s; the only adapter is standalone" a)])))

  (define (chezstro-library-dir)
    (let loop ([ds (library-directories)])
      (cond [(null? ds) (fail "can't find the chezstro libraries to bundle")]
            [(file-exists? (path-join (caar ds) "chezstro" "build.sls")) (path-join (caar ds) "chezstro")]
            [else (loop (cdr ds))])))

  (define server-run-script
    "#!/bin/sh
# Generated by chezstro build (adapter standalone). Serves this site: static
# files from the directory above, on-demand pages from ./project.
#   sh _server/run [--host 0.0.0.0] [--port 8080]     or set HOST / PORT
DIR=\"$(cd \"$(dirname \"$0\")\" && pwd)\"
CHEZ=\"${CHEZ:-$(command -v chez || command -v chezscheme || command -v scheme || true)}\"
if [ -z \"$CHEZ\" ]; then
  echo \"chezstro: Chez Scheme 10 not found (install it, or set CHEZ=/path/to/scheme)\" >&2
  exit 127
fi
exec \"$CHEZ\" -q --libdirs \"$DIR/lib\" --script \"$DIR/entry.ss\" \"$@\"
")

  (define server-entry-script
    ";; Generated by chezstro build (adapter standalone); run it with _server/run.
(import (chezscheme) (chezstro server))
(let* ([script (car (command-line))]
       [dir (let loop ([i (- (string-length script) 1)])
              (cond [(< i 0) \".\"] [(char=? (string-ref script i) #\\/) (substring script 0 i)] [else (loop (- i 1))]))]
       [abs (if (and (> (string-length dir) 0) (char=? (string-ref dir 0) #\\/))
                dir
                (string-append (current-directory) \"/\" dir))])
  (guard (c [#t (display \"chezstro: \" (current-error-port))
                (display-condition c (current-error-port))
                (newline (current-error-port))
                (exit 1)])
    (serve-standalone abs (cdr (command-line)))))
")

  (define (write-server-bundle! root out-dir)
    (let ([bundle (path-join out-dir "_server")] [lib (chezstro-library-dir)])
      (for-each (lambda (rel)
                  (when (string-suffix? ".sls" rel)
                    (copy-file (path-join lib rel) (path-join bundle "lib" "chezstro" rel))))
                (directory-walk lib))
      (let ([config (path-join root "chezstro.config.ss")])
        (when (file-exists? config) (copy-file config (path-join bundle "project" "chezstro.config.ss"))))
      (let ([src (path-join root "src")])
        (for-each (lambda (rel)
                    (unless (exists (lambda (seg) (string-prefix? "." seg)) (path-split-segments rel))
                      (copy-file (path-join src rel) (path-join bundle "project" "src" rel))))
                  ;; chezstro-r4d.9: links are not followed into the bundle
                  (let-values ([(files links) (directory-walk/no-links src)]) files)))
      ;; chezstro-r4d.8: integration files may live outside src/
      (for-each (lambda (i)
                  (when (and (string? i) (string-suffix? ".ss" i)
                             (not (string-prefix? "/" i))
                             (not (member ".." (path-split-segments i)))
                             (file-regular? (path-join root i)))
                    (copy-file (path-join root i) (path-join bundle "project" i))))
                (let ([is (config-ref 'integrations '())]) (if (list? is) is '())))
      ;; chezstro-pfu.8: the files content loaders read outside src/
      (for-each (lambda (rel) (copy-file (path-join root rel) (path-join bundle "project" rel)))
                (filter (lambda (rel) (not (string-prefix? "src/" rel)))
                        (guard (c [#t (fail "(adapter . standalone): a content loader's files can't be taken into the server: ~a" (condition->string c))])
                          (loader-files))))
      ;; chezstro-2tg.5: fonts, so the server never downloads them
      (let ([cache (font-cache-dir)])
        (when (file-directory? cache)
          (for-each (lambda (f) (unless (string-suffix? ".tmp" f)
                                  (copy-file (path-join cache f) (path-join bundle "project" ".chezstro-cache" "fonts" f))))
                    (directory-list cache))))
      (for-each (lambda (rel)
                  (unless (or (string-prefix? "/" rel) (member ".." (path-split-segments rel)) (string-prefix? "src/" rel))
                    (when (file-regular? (path-join root rel)) (copy-file (path-join root rel) (path-join bundle "project" rel)))))
                (font-source-files))
      ;; chezstro-ui2.2: compiled islands, which a server rendering them imports
      (for-each   ; chezstro-ui2.5: and Svelte's and Solid's server builds
        (lambda (d)
          (let ([c (path-join root ".chezstro-cache" d)])
            (when (file-directory? c)
              (for-each (lambda (f) (copy-file (path-join c f) (path-join bundle "project" ".chezstro-cache" d f)))
                        (directory-walk c)))))
        '("islands" "islands-ssr"))
      ;; chezstro-ui2.1, chezstro-ui2.2: the processed stylesheets' and scripts' names,
      ;; so the server needn't redo them
      (for-each (lambda (m)
                  (when (file-regular? m)
                    (copy-file m (path-join bundle "project" ".chezstro-cache" (car (last-pair (path-split-segments m)))))))
                (asset-manifest-files))
      ;; chezstro-pfu.4: pages were encrypted with this key; the server needs it
      (let ([key (islands-key-file root)])
        (when (and (file-exists? key) (not (islands-env-key root)))   ; an env key is the server's to set
          (write-private-file (islands-key-file (path-join bundle "project")) (read-file-string key))))
      ;; chezstro-2tg.9
      (let ([id (islands-key-id-file root)])
        (when (file-exists? id) (copy-file id (islands-key-id-file (path-join bundle "project")))))
      (write-file-string (path-join bundle "entry.ss") server-entry-script)
      (write-file-string (path-join bundle "run") server-run-script)
      (chmod (path-join bundle "run") #o755)))

  ;; chezstro-s5o: an absolute directory to build into instead of out-dir
  ;; (used by `chezstro check`); still guarded by the marker file.
  (define build-out-dir-override (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread

  ;; Builds the project at root. Returns a build-result whose pages are
  ;; (url . output-relative-path) pairs in build order.
  (define build-site
    (case-lambda
      [(root) (build-site root #f)]
      [(root dev?)
       (let* ([start (real-time)]
              [config (load-config root)])
         (parameterize ([current-root root] [current-config config] [current-dev? dev?] [current-out-dir #f]
                        [highlighting? (and (alist-ref config 'highlight #t) #t)]
                        [markdown-evaluator #f]
                        [markdown-transforms '()]   ; chezstro-x8u
                        [component-registry (make-eq-hashtable)]   ; chezstro-pfu.7.1: the build's own
                        [current-env #f]   ; chezstro-pfu.5
                        [toolbar-apps '()])   ; chezstro-ui2.9
           (let* ([integrations (begin
                                  ;; chezstro-pfu.5: config hooks may read the env too
                                  (current-env (load-env root (config-ref 'env #f)))
                                  (configure-integrations root))]   ; chezstro-x8u, chezstro-3kh
                  [_ (begin
                       (highlighting? (and (config-ref 'highlight #t) #t))
                       (markdown-transforms (map (lambda (np) (lambda (nodes) (run-hook np nodes)))   ; chezstro-hxn
                                                 (integration-procs integrations 'transform-markdown))))]
                  [html-transforms (integration-procs integrations 'transform-html)]
                  [_ (toolbar-apps (dev-toolbar-apps integrations))]   ; chezstro-ui2.9
                  ;; chezstro-pfu.5: again if an integration changed the declarations
                  [_ (unless (equal? (config-ref 'env #f) (alist-ref config 'env #f))
                       (current-env (load-env root (config-ref 'env #f))))]
                  [out-dir (let ([o (build-out-dir-override)])
                             (if o
                                 (begin (when (and (file-directory? o) (pair? (directory-list o))
                                                   (not (file-exists? (path-join o build-marker))))
                                          (fail "refusing to build into ~a: not created by chezstro" o))
                                        o)
                                 (safe-out-dir! root (config-ref 'out-dir "dist"))))]
                  [_ (current-out-dir out-dir)]   ; chezstro-7n4: images write here
                  [fmt (let ([f (config-ref 'format 'directory)]) (if (string? f) (string->symbol f) f))]
                  [pages-dir (src-path "pages")]
                  [written (make-hashtable string-hash string=?)]
                  [islands-used (make-hashtable string-hash string=?)]
                  [router-used? #f]
                  [project #f]   ; chezstro-px0
                  [pages '()])
             (unless (file-directory? pages-dir) (fail "no src/pages directory in ~a" root))
             (validate-i18n!)  ; chezstro-dx4
             (reset-components!)
             (reset-content!) (reset-server-islands-used!)   ; chezstro-pfu.4
             (reset-island-ssr!)   ; chezstro-2tg.1
             (reset-island-modules!)   ; chezstro-ui2.2
             (reset-scheme-islands!)   ; chezstro-88b.4
             (reset-fonts!)   ; chezstro-2tg.5
             (reset-assets!)   ; chezstro-ui2.1, chezstro-ui2.2
             ;; chezstro-7n4
             (reset-images!)
             (register-image-components!)
             ;; chezstro-9yf
             (register-component! 'Code code-component)
             ;; chezstro-n2v
             (register-component! 'ViewTransitions view-transitions-component)
             (let ([base-env (fresh-base-env)])
               (let ([content-config (src-path "content" "config.ss")])
                 (when (file-exists? content-config)
                   (with-file-context content-config (lambda () (eval-forms (read-forms content-config) base-env)))))
               ;; chezstro-kzs: {,expr} in .mdx evaluates in the project environment
               ;; chezstro-czf: each expression gets its own copy of the
               ;; environment, so set!/define cannot leak between pages
               (markdown-evaluator
                 (lambda (expr fm) (eval `(let ([frontmatter ',fm]) ,expr) (copy-environment base-env #t))))
               (load-source-dir base-env (src-path "components"))
               (load-source-dir base-env (src-path "layouts"))
               ;; chezstro-px0
               (set! project (make-project root (current-config) dev? out-dir integrations base-env
                                           (markdown-evaluator) (markdown-transforms) (highlighting?)
                                           (scan-on-demand-routes pages-dir base-env)
                                           (load-middleware base-env)   ; chezstro-pfu.1
                                           (load-actions base-env)   ; chezstro-pfu.2
                                           (component-registry)   ; chezstro-pfu.7.1
                                           (make-hashtable string-hash string=?)   ; chezstro-pfu.7.4
                                           (current-env)))   ; chezstro-pfu.5
               (let ([k (open-only)]) (when k (k project)))
               (remove-tree out-dir)
               (mkdir-p out-dir)
               (write-file-string (path-join out-dir build-marker) "Created by chezstro; deleted and rebuilt on every build.\n")
               ;; chezstro-x8u
               (for-each (lambda (np) (run-hook np out-dir)) (integration-procs integrations 'build-start))
               ;; public/ first; pages may not overwrite it silently
               (let ([public (path-join root "public")])
                 ;; chezstro-r4d.9: _assets/ is only ever chezstro's hashed images,
                 ;; which is what lets servers and hosts cache it forever
                 (when (file-exists? (path-join public "_assets"))
                   (fail "public/_assets/ is reserved for chezstro's processed images and fonts; move those files to another folder"))
                 (for-each (lambda (rel)
                             (copy-file (path-join public rel) (path-join out-dir rel))
                             (hashtable-set! written rel "public/"))
                           (directory-walk public)))
               (let ([emit! (lambda (route url out-rel content)
                              (let ([prev (hashtable-ref written out-rel #f)])
                                (when prev
                                  (fail "~a: output ~a already produced by ~a" (route-file route) out-rel prev)))
                              (hashtable-set! written out-rel (path-join "src/pages" (route-file route)))
                              (let ([dest (path-join out-dir out-rel)]
                                    ;; chezstro-x8u: transform-html hooks
                                    [content (if (and (string? content) (string-suffix? ".html" out-rel))
                                                 (fold-left (lambda (html np)
                                                              (let ([r (run-hook np html url)])
                                                                (unless (string? r)
                                                                  (fail "integration ~a: transform-html must return a string" (car np)))
                                                                r))
                                                            content html-transforms)
                                                 content)])
                                (if (bytevector? content) (write-file-bytes dest content) (write-file-string dest content)))
                              (when (and (string? content) (string-contains content "_chezstro/router.js"))
                                (set! router-used? #t))
                              (set! pages (cons (cons url out-rel) pages)))])
                 (for-each
                   (lambda (route)
                     (let ([file (path-join pages-dir (route-file route))])
                       (with-file-context file
                         (lambda ()
                           (case (route-kind route)
                             [(html markdown)   ; chezstro-ui2.12: through prerender-route
                              (when (route-dynamic? route)
                                (fail "dynamic routes are not supported for ~a pages" (if (eq? (route-kind route) 'html) ".html" ".md")))
                              (let ([url (route-url route '() fmt)])
                                (let-values ([(html islands) (prerender-route project route file #f '() '() url)])
                                  (vector-for-each (lambda (k) (hashtable-set! islands-used k file)) (hashtable-keys islands))
                                  (emit! route url (route-output-path route '() fmt) html)))]
                             [else
                              (let ([forms (read-forms file)])
                                (when (null? forms) (fail "page is empty"))
                                ;; chezstro-px0: on-demand routes render per request
                                (unless (exists (lambda (r) (string=? (route-file r) (route-file route))) (project-on-demand project))
                                (let ([run (page-runner base-env forms)])   ; chezstro-pfu.7.4: compiled once for every path
                                (for-each
                                  (lambda (sp)
                                    (let* ([params (alist-ref sp 'params)]
                                           [props (alist-ref sp 'props)]
                                           [url (route-url route params fmt)])
                                      (let-values ([(out islands) (prerender-route project route file run params props url)])   ; chezstro-ui2.12
                                        (vector-for-each (lambda (k) (hashtable-set! islands-used k file)) (hashtable-keys islands))
                                        (emit! route url (route-output-path route params fmt) out))))
                                  (route-static-paths route forms base-env)))))])))))
                   (discover-routes pages-dir)))
               ;; chezstro-9ms: redirects -> meta-refresh pages
               (let ([base (config-ref 'base "/")] [site (config-ref 'site #f)] [built (reverse pages)])
                 (define (write-redirect! from to)
                   (let* ([segs (path-split-segments (percent-decode from))]   ; chezstro-xm6: real file names
                          [out-rel (cond [(null? segs) "index.html"]
                                         [(let ([l (car (last-pair segs))]) (or (string-suffix? ".html" l) (string-suffix? ".htm" l)))
                                          (string-join segs "/")]
                                         [(eq? fmt 'file) (string-append (string-join segs "/") ".html")]
                                         [else (string-append (string-join segs "/") "/index.html")])]
                          [external? (or (string-prefix? "http:" to) (string-prefix? "https:" to) (string-prefix? "//" to))]
                          ;; chezstro-xm6: encode the path part, keep ?query / #hash
                          [to (if external?
                                  to
                                  (let ([cut (let ([q (string-index to #\?)] [h (string-index to #\#)])
                                               (cond [(and q h) (min q h)] [else (or q h)]))])
                                    (if cut
                                        (string-append (encode-path (substring to 0 cut)) (substring to cut (string-length to)))
                                        (encode-path to))))]
                          [target (if external? to (if (string=? base "/") to (path-join base to)))]
                          [canonical (if (and site (not external?))
                                         (string-append (if (string-suffix? "/" site) (substring site 0 (- (string-length site) 1)) site) target)
                                         target)])
                     (let ([prev (hashtable-ref written out-rel #f)])
                       (when prev (fail "redirect from ~a collides with ~a (output ~a)" from prev out-rel)))
                     (hashtable-set! written out-rel (string-append "redirect " from))
                     (write-file-string (path-join out-dir out-rel) (redirect-page from target canonical))))
                 (for-each
                   (lambda (r)
                     (let ([src (redirect-source r)] [dest (redirect-destination r)])
                       (if (string-index src #\[)
                           (begin
                             (unless (string-prefix? "/" dest)
                               (fail "dynamic redirect ~a needs an internal destination pattern" src))
                             ;; match built URLs (minus .html in file format) and
                             ;; redirect to the page actually built
                             (for-each (lambda (p)
                                         (let* ([u (car p)]
                                                [u* (if (and (eq? fmt 'file) (string-suffix? ".html" u))
                                                        (substring u 0 (- (string-length u) 5)) u)]
                                                [m (match-pattern dest u*)])
                                           (when m (write-redirect! (fill-pattern src m) u))))
                                       built))
                           (write-redirect! src dest))))
                   (parse-redirects (config-ref 'redirects '())))
                 ;; chezstro-dx4: i18n fallbacks and the prefixed root
                 (when (i18n-enabled?)
                   (let ([built-urls (let ([h (make-hashtable string-hash string=?)])
                                       (for-each (lambda (p) (hashtable-set! h (car p) #t)) built)
                                       h)])
                     (define (free? url)
                       (and (not (hashtable-ref built-urls url #f))
                            ;; chezstro-hxn: an on-demand page answers there
                            (not (exists (lambda (rt) (route-match rt url fmt)) (project-on-demand project)))
                            (let ([segs (path-split-segments url)])
                              (not (exists (lambda (rel) (hashtable-ref written rel #f))
                                           (if (null? segs)
                                               '("index.html")
                                               (let ([j (string-join segs "/")])
                                                 (list j (string-append j ".html") (string-append j "/index.html")))))))))
                     (for-each
                       (lambda (fb)
                         (for-each
                           (lambda (p)
                             (when (and (string-suffix? ".html" (cdr p))
                                        (not (member (cdr p) '("404.html" "500.html")))
                                        (equal? (url-locale (car p)) (cdr fb)))
                               (let ([target (localize-path (car fb) (strip-locale (car p)))])
                                 (when (free? target)
                                   (hashtable-set! built-urls target #t)
                                   (write-redirect! target (car p))))))
                           built))
                       (i18n-fallbacks))
                     (when (and (i18n-prefix-default?) (free? "/"))
                       (write-redirect! "/" (localize-path (i18n-default-locale) "/"))))))
               ;; islands
               (let ([islands-dir (src-path "islands")])
                 (vector-for-each
                   (lambda (name)
                     (unless (or (island-source name) (scheme-island-source name))   ; chezstro-ui2.2: or .ts, .tsx, .jsx; chezstro-88b.4: .ss
                       (fail "island ~a is used by ~a but src/islands/~a.js (or .ts, .tsx, .jsx, .ss) does not exist"
                             name (hashtable-ref islands-used name "?") name)))
                   (hashtable-keys islands-used))
                 (for-each (lambda (rel)
                             ;; chezstro-ui2.2: TypeScript and JSX are served compiled
                             (unless (or (compiled-island-ext? rel) (string-suffix? ".ss" (string-downcase rel)))   ; chezstro-88b.4: Scheme goes compiled
                               ;; chezstro-ui2.3: plain JavaScript minified when esbuild is there
                               (if (let ([r (string-downcase rel)]) (or (string-suffix? ".js" r) (string-suffix? ".mjs" r)))
                                   (write-file-string (path-join out-dir "_islands" rel)
                                                      (maybe-minify-js (string-append "src/islands/" rel)
                                                                       (let ([s (read-file-string (path-join islands-dir rel))]) (if (string? s) s ""))))
                                   (copy-file (path-join islands-dir rel) (path-join out-dir "_islands" rel)))))
                           (directory-walk islands-dir))
                 (emit-island-modules! out-dir)   ; chezstro-ui2.2
                 (emit-scheme-islands! out-dir island-source (pair? (project-on-demand project)))   ; chezstro-88b.4, chezstro-88b.5
                 ;; chezstro-px0: on-demand pages may use either runtime
                 (when (or (> (hashtable-size islands-used) 0) (pair? (project-on-demand project))
                           (server-islands-used))   ; chezstro-pfu.4: islands inside server islands
                   (write-file-string (path-join out-dir "_chezstro" "islands.js") islands-runtime-js)
                   ;; chezstro-apz
                   (for-each (lambda (a) (write-file-string (path-join out-dir "_chezstro" "frameworks" (string-append (car a) ".js")) (cdr a)))
                             framework-adapters))
                 (when (or router-used? (pair? (project-on-demand project)))
                   (write-file-string (path-join out-dir "_chezstro" "router.js") router-js))
                 ;; chezstro-ui2.6
                 (when (prefetch-setting)
                   (write-file-string (path-join out-dir "_chezstro" "prefetch.js") prefetch-js))
                 ;; chezstro-pfu.2
                 (when (project-actions project)
                   (write-file-string (path-join out-dir "_chezstro" "actions.js")
                                      (actions-js (let ([b (config-ref 'base "/")]) (if (string-suffix? "/" b) b (string-append b "/")))))))
               ;; chezstro-pfu.5: client variables for island scripts
               (let ([js (env-client-js (current-env))])
                 (when js (write-file-string (path-join out-dir "_chezstro" "env.js") js)))
               ;; chezstro-r4d.5: host config for static deploys
               (let ([targets (deploy-targets (config-ref 'deploy #f))])
                 (when (pair? targets)
                   (when (pair? (project-on-demand project))
                     (fail "deploy ~a serves files only, but ~a render on demand; deploy with chezstro serve instead"
                           (string-join (map symbol->string targets) ", ")
                           (string-join (map (lambda (r) (string-append "src/pages/" (route-file r))) (project-on-demand project)) ", ")))
                   (for-each (lambda (f) (write-file-string (path-join out-dir (car f)) (cdr f)))
                             (deploy-files targets (parse-redirects (config-ref 'redirects '())) (config-ref 'base "/") fmt
                                           (lambda (name)
                                             (let ([f (path-join out-dir name)])
                                               (and (file-exists? f) (read-file-string f))))))))
               ;; chezstro-x8u: build-done hooks (the sitemap is one)
               (for-each (lambda (np) (run-hook np out-dir (reverse pages)))
                         (integration-procs integrations 'build-done))
               ;; chezstro-2tg.9: which key the pages' islands need
               ;; not for `chezstro check`, whose build isn't the one served
               (unless (build-out-dir-override)
                 (if (server-islands-used)
                     (write-islands-key-id! root)
                     (let ([id (islands-key-id-file root)]) (when (file-exists? id) (delete-file id)))))
               ;; chezstro-2tg.5: every configured font, so no server downloads one
               (prepare-fonts!)
               ;; chezstro-ui2.1, chezstro-ui2.2: every stylesheet and script, and the lists the server reads
               (prepare-assets! (not (build-out-dir-override)))
               ;; chezstro-pfu.5: a secret must not end up in a file anyone can download
               (check-secret-leaks! out-dir (env-secret-values (current-env)))
               ;; chezstro-r4d.6: (adapter . standalone) bundles a production server
               ;; chezstro-r4d.8: after build-done hooks, which needn't see it
               (when (and (eq? (adapter) 'standalone) (not dev?) (not (build-out-dir-override)))
                 (when (pair? (deploy-targets (config-ref 'deploy #f)))
                   (fail "(adapter . standalone) builds a server; it can't be combined with deploy"))
                 (write-server-bundle! root out-dir))
               (set-active-integrations! integrations))
             (make-build-result (reverse pages) out-dir
                                (- (real-time) start)
                                project (project-on-demand project)))))]))
  )
