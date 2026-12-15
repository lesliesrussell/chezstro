;; chezstro-r4d.1
;; The site shell: header, sidebar, and a content column.
(define-component (Layout title [description #f] [current #f] [headings '()])
  (let ([site (config-ref 'title "Docs")])
    `(html (@ (lang "en"))
       (head
         (meta (@ (charset "utf-8")))
         (meta (@ (name "viewport") (content "width=device-width, initial-scale=1")))
         (title ,(if (string=? title site) site (string-append title " · " site)))
         (meta (@ (name "description") (content ,(or description site))))
         (link (@ (rel "icon") (type "image/svg+xml") (href ,(href "/favicon.svg")))))
       (body
         (header (@ (class "topbar"))
           (a (@ (class "brand") (href ,(href "/"))) (span (@ (class "logo")) "λ") ,site))
         (div (@ (class "shell"))
           (details (@ (class "menu") (open #t))
             (summary "Menu")
             (Sidebar (@ (current ,current))))
           (main (@ (class "content")) (slot))
           ,(let ([toc (filter (lambda (h) (= (alist-ref h 'depth) 2)) headings)])
              (if (null? toc)
                  '(aside (@ (class "toc")))
                  `(aside (@ (class "toc"))
                     (h2 "On this page")
                     (ul ,@(map (lambda (h) `(li (a (@ (href ,(string-append "#" (alist-ref h 'slug)))) ,(alist-ref h 'text))))
                                toc))))))
         (style (@ (global)) "
:root { --ink: #1c1b22; --muted: #6b6878; --paper: #ffffff; --panel: #f7f6f2; --rule: #e8e5dc;
        --accent: #b4441b; --accent-soft: #fbeee6; --hover: #f1efe9; --code-bg: #f1efe9;
        font-family: ui-sans-serif, system-ui, -apple-system, 'Segoe UI', sans-serif; line-height: 1.65;
        color: var(--ink); background: var(--paper); }
@media (prefers-color-scheme: dark) {
  :root { --ink: #ecebf2; --muted: #a29fb0; --paper: #16151b; --panel: #1d1c23; --rule: #2e2c36;
          --accent: #ff9f6b; --accent-soft: #3a2519; --hover: #24232b; --code-bg: #24232b; }
}
* { box-sizing: border-box; }
body { margin: 0; }
a { color: var(--accent); text-underline-offset: 0.18em; }
code, pre { font-family: ui-monospace, 'SF Mono', Menlo, Consolas, monospace; font-size: 0.9em; }
:not(pre) > code { background: var(--code-bg); padding: 0.1em 0.35em; border-radius: 4px; }
.topbar { position: sticky; top: 0; z-index: 2; display: flex; align-items: center; height: 3.5rem; padding: 0 1.25rem;
          background: var(--paper); border-bottom: 1px solid var(--rule); }
.brand { display: flex; align-items: center; gap: 0.6rem; font-weight: 700; color: var(--ink); text-decoration: none; }
.logo { display: grid; place-items: center; width: 1.8rem; height: 1.8rem; border-radius: 7px; background: #1b1830; color: #ffb454; box-shadow: inset 0 0 0 1px var(--rule); font-family: Georgia, serif; }
.shell { display: grid; grid-template-columns: 16rem minmax(0, 1fr) 13rem; max-width: 84rem; margin: 0 auto; }
.menu { position: sticky; top: 3.5rem; align-self: start; max-height: calc(100vh - 3.5rem); overflow-y: auto;
        padding: 1.5rem 1rem; border-right: 1px solid var(--rule); }
.menu summary { display: none; }
.content { padding: 2rem 3rem 5rem; min-width: 0; }
.content h1 { font-size: 2.2rem; line-height: 1.2; margin: 0 0 0.5rem; letter-spacing: -0.01em; }
.content h2 { margin-top: 2.5rem; padding-top: 1rem; border-top: 1px solid var(--rule); }
.content blockquote { margin: 1.5rem 0; padding: 0.25rem 1rem; border-left: 3px solid var(--accent); background: var(--panel); color: var(--muted); }
.content table { border-collapse: collapse; width: 100%; }
.content th, .content td { text-align: left; padding: 0.45rem 0.6rem; border-bottom: 1px solid var(--rule); }
.toc { position: sticky; top: 3.5rem; align-self: start; padding: 2rem 1rem; font-size: 0.88rem; }
.toc h2 { font-size: 0.75rem; text-transform: uppercase; letter-spacing: 0.1em; color: var(--muted); margin: 0 0 0.5rem; }
.toc ul { list-style: none; margin: 0; padding: 0; }
.toc a { display: block; padding: 0.2rem 0; color: var(--muted); text-decoration: none; }
.toc a:hover { color: var(--accent); }
@media (max-width: 70rem) { .shell { grid-template-columns: 15rem minmax(0, 1fr); } .toc { display: none; } }
@media (max-width: 48rem) {
  .shell { display: block; }
  .menu { position: static; max-height: none; border-right: 0; border-bottom: 1px solid var(--rule); padding: 0.75rem 1.25rem; }
  .menu:not([open]) { padding-bottom: 0.75rem; }
  .menu summary { display: list-item; cursor: pointer; font-weight: 600; margin-bottom: 0.5rem; }
  .content { padding: 1.5rem 1.25rem 4rem; }
}
")))))
