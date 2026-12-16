;; chezstro-r4d.1
;; Rendered for every request (the config sets (output . server)).
;; A POST stores your name in a cookie and redirects back (post/redirect/get).
(define (posted-name)
  ;; chezstro-r4d.4: request-form raises unless the body is a urlencoded form
  (guard (c [#t #f]) (or (request-form "name") "")))

(if (string=? (request-method) "POST")
    (let ([name (posted-name)])
      (cond
        [(not name) (set-status! 400) "expected a form submission"]
        [(string=? name "")
         (set-cookie! "name" "" '((max-age . 0) (path . "/")))
         (redirect (href "/") 303)]
        [else
         (set-cookie! "name" name '((max-age . 31536000) (path . "/") (http-only . #t) (same-site . "Lax")))
         (redirect (href "/") 303)]))
    (let* ([name (local-ref 'visitor)]   ; chezstro-pfu.1: set by src/middleware.ss
           [visits (+ 1 (or (string->number (or (request-cookie "visits") "0")) 0))])
      (set-cookie! "visits" (number->string visits) '((max-age . 31536000) (path . "/") (same-site . "Lax")))
      (set-header! "Cache-Control" "no-store")
      `(Layout (@ (title ,(config-ref 'title "chezstro")))
         (h1 ,(if name (string-append "Welcome back, " name ".") "Hello, stranger."))
         (p "This page is rendered on the server for each request. Reload it and watch the numbers change.")
         (div (@ (class "card"))
           (dl (@ (class "facts"))
             (dt "Rendered at") (dd ,(date-and-time))
             (dt "Request") (dd (code ,(request-method) " " ,(request-path)))
             (dt "Your visits") (dd ,(number->string visits) " (a cookie)")
             (dt "User agent") (dd ,(or (request-header "user-agent") "unknown"))))
         (form (@ (class "card") (method "post"))
           (label (@ (for "name")) "What should we call you?")
           (div (@ (class "row"))
             (input (@ (id "name") (name "name") (value ,(or name "")) (autocomplete "given-name")))
             (button (@ (type "submit")) "Save"))
           (p (@ (class "hint")) "Saved in an http-only cookie. Submit it empty to forget."))
         (div (@ (class "card"))
           (h2 "Where to look")
           (ul
             (li (code "src/pages/index.ss") ": this page. It reads cookies and handles the form.")
             (li (code "src/pages/api/hello.json.ss") ": a JSON endpoint that reads the query string.")
             (li (code "src/pages/about.ss") ": prerendered at build time with " (code "(define prerender #t)") ".")
             ;; chezstro-pfu.1
             (li (code "src/middleware.ss") ": runs around every request. It adds headers and reads your name into "
                 (code "locals") ".")))
         (style "
h1 { font-size: 2.2rem; margin: 0 0 0.5rem; }
.facts { display: grid; grid-template-columns: max-content 1fr; gap: 0.4rem 1.25rem; margin: 0; }
dt { color: var(--muted); }
dd { margin: 0; overflow-wrap: anywhere; }
label { font-weight: 600; }
.row { display: flex; gap: 0.6rem; margin-top: 0.5rem; }
input { flex: 1; min-width: 0; font: inherit; padding: 0.5rem 0.7rem; border: 1px solid var(--rule); border-radius: 8px; }
button { font: inherit; font-weight: 600; padding: 0.5rem 1.1rem; border: 0; border-radius: 8px; background: var(--accent); color: white; cursor: pointer; }
.hint { color: var(--muted); font-size: 0.9rem; margin: 0.5rem 0 0; }
h2 { font-size: 1.1rem; margin: 0 0 0.5rem; }
"))))
