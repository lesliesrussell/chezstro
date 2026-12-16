#!chezscheme
;; chezstro-ui2.12
;; The Container API: a project's components and pages rendered outside a
;; build, for tests and for other servers.
;;
;;   (define c (open-container "path/to/site"))
;;   (render-component c 'Card '((title . "Hi")) '((p "child")))  ; -> HTML string
;;   (render-page c "/blog/hello/")                               ; -> response
;;   (render-page-html c "/about/")                               ; -> HTML string
(library (chezstro container)
  (export open-container container? container-project
          render-component render-page render-page-html
          container-request
          response? response-status response-headers response-body)
  (import (chezscheme) (chezstro util) (chezstro request)
          (only (chezstro build) open-project project-config project-out-dir project-root
                render-component-in render-path-in project-with-out-dir)
          (only (chezstro server) rewrite-matcher mime-type decode-url-path))

  ;; project: what renders, writing processed images to .chezstro-cache/container
  ;; (never into the build's out-dir); rematch: for middleware rewrites, which
  ;; also reach the files of the last build
  (define-record-type container (fields project rematch))

  ;; root: the project folder. dev? #t renders as `chezstro dev` would.
  (define open-container
    (case-lambda
      [(root) (open-container root #f)]
      [(root dev?)
       (unless (file-directory? root) (error 'open-container "no such folder" root))
       (let* ([p (open-project root dev?)]
              [cp (project-with-out-dir p (path-join (project-root p) ".chezstro-cache" "container"))]
              [base (let ([b (assq 'base (project-config p))]) (if (and b (string? (cdr b))) (cdr b) "/"))]
              [server (rewrite-matcher p (project-out-dir p) base)])
         ;; a rewrite to a prerendered page renders it afresh; the last build's
         ;; files (and its 404) only when no page answers
         (make-container cp
           (lambda (target)
             (let ([m (server target)])
               (if (not (response? m))
                   m
                   (let ([path (let ([t (let ([q (string-index target #\?)]) (if q (substring target 0 q) target))])
                                 (cond [(string=? base "/") t]
                                       [(string-prefix? (trim-slash base) t)
                                        (let ([r (substring t (string-length (trim-slash base)) (string-length t))])
                                          (if (string=? r "") "/" r))]
                                       [else #f]))])
                     (or (and path
                              (guard (e [#t #f])
                                (render-path-in cp (container-request path) #f mime-type)))
                         m)))))))]))

  ;; A GET request for a URL path, "/a/?x=1", with headers ((name . value) ...).
  (define container-request
    (case-lambda
      [(path) (container-request path '() "GET" (make-bytevector 0))]
      [(path headers) (container-request path headers "GET" (make-bytevector 0))]
      [(path headers method body)
       (let* ([path (let ([h (string-index path #\#)]) (if h (substring path 0 h) path))]   ; no fragment
              [q (string-index path #\?)]
              [p (if q (substring path 0 q) path)])
         (make-request method (decode-url-path p) path
                       (map (lambda (h) (cons (string-downcase (car h)) (cdr h))) headers)
                       (if (string? body) (string->utf8 body) body)))]))

  (define (trim-slash s) (if (string-suffix? "/" s) (substring s 0 (- (string-length s) 1)) s))
  (define (as-request r) (if (string? r) (container-request r) r))

  ;; name: a component's symbol; props: an alist; children: SXML nodes;
  ;; request: a URL path or a request, for components that read it
  (define render-component
    (case-lambda
      [(c name) (render-component c name '() '() "/")]
      [(c name props) (render-component c name props '() "/")]
      [(c name props children) (render-component c name props children "/")]
      [(c name props children request)
       (let ([res (render-component-in (container-project c) (if (string? name) (string->symbol name) name)
                                       props children (as-request request))])
         (unless (= (response-status res) 200)   ; the middleware answered instead
           (error 'render-component (format "the middleware answered ~a with ~a" (request-path* (as-request request)) (response-status res))))
         (body-string res))]))

  ;; request: a URL path or a request (container-request)
  (define (render-page c request) (render-path-in (container-project c) (as-request request) (container-rematch c) mime-type))

  (define (render-page-html c request)
    (let ([res (render-page c request)])
      (unless (= (response-status res) 200)
        (error 'render-page-html (format "~a answered ~a" (request-path* (as-request request)) (response-status res))))
      (body-string res)))

  (define (body-string res)
    (let ([b (response-body res)])
      (cond [(string? b) b]
            [(bytevector? b) (utf8->string b)]
            [else (error 'render-page "a streamed response; read it with render-page")]))))
