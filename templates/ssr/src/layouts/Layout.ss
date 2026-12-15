;; chezstro-r4d.1
(define-component (Layout title)
  (let ([site (config-ref 'title "chezstro")])
    `(html (@ (lang "en"))
       (head
         (meta (@ (charset "utf-8")))
         (meta (@ (name "viewport") (content "width=device-width, initial-scale=1")))
         (title ,(if (string=? title site) site (string-append title " · " site)))
         (link (@ (rel "icon") (type "image/svg+xml") (href ,(href "/favicon.svg")))))
       (body
         (header (@ (class "bar"))
           (a (@ (class "brand") (href ,(href "/"))) "λ " ,site)
           (nav (a (@ (href ,(href "/"))) "Home")
                (a (@ (href ,(href "/api/hello.json?name=Scheme"))) "API")
                (a (@ (href ,(href "/about/"))) "About")))
         (main (slot))
         (style (@ (global)) "
:root { --ink: #17151f; --muted: #6a6676; --paper: #f6f5f1; --card: #fff; --rule: #e4e1d8; --accent: #0f766e;
        font-family: ui-sans-serif, system-ui, -apple-system, 'Segoe UI', sans-serif; line-height: 1.6; color: var(--ink); background: var(--paper); }
* { box-sizing: border-box; }
body { margin: 0; }
a { color: var(--accent); }
code { font-family: ui-monospace, 'SF Mono', Menlo, monospace; font-size: 0.9em; background: #ece9e1; padding: 0.1em 0.35em; border-radius: 4px; }
.bar { display: flex; align-items: center; justify-content: space-between; gap: 1rem; padding: 0.9rem 1.5rem; border-bottom: 1px solid var(--rule); background: var(--card); }
.bar nav { display: flex; gap: 1.1rem; }
.bar a { text-decoration: none; }
.brand { font-weight: 700; color: var(--ink); }
main { max-width: 46rem; margin: 0 auto; padding: 2.5rem 1.25rem 4rem; }
.card { background: var(--card); border: 1px solid var(--rule); border-radius: 14px; padding: 1.25rem 1.5rem; margin: 1.25rem 0; }
")))))
