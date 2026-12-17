;; chezstro-vcg.7
;; The landing page's shell: a top bar and a footer around a full-width
;; page, with no sidebar. The docs pages keep using Layout.
(define-component (Landing title [description #f])
  (let ([site (config-ref 'title "Docs")])
    `(html (@ (lang "en"))
       (head
         (meta (@ (charset "utf-8")))
         (meta (@ (name "viewport") (content "width=device-width, initial-scale=1")))
         (meta (@ (name "color-scheme") (content "light dark")))
         (title ,(if (string=? title site) site (string-append title " · " site)))
         (meta (@ (name "description") (content ,(or description site))))
         (link (@ (rel "icon") (type "image/svg+xml") (href ,(href "/favicon.svg")))))
       (body
         (a (@ (class "skip") (href "#main")) "Skip to content")
         (header (@ (class "bar"))
           (div (@ (class "bar-inner"))
             (a (@ (class "brand") (href ,(href "/"))) (span (@ (class "logo")) "λ") ,site)
             (nav (@ (aria-label "Site"))
               (a (@ (href ,(href "/docs/introduction/"))) "Docs")
               (a (@ (href "https://github.com/lesliesrussell/chezstro")) "GitHub"))))
         (main (@ (id "main")) (slot))
         (footer (@ (class "foot"))
           (div (@ (class "foot-inner"))
             (p (span (@ (class "logo")) "λ")
                "This site is built with chezstro. MIT licensed.")
             (nav (@ (aria-label "Footer"))
               (a (@ (href ,(href "/docs/quick-start/"))) "Quick start")
               (a (@ (href ,(href "/docs/coming-from-astro/"))) "Coming from Astro")
               (a (@ (href "https://github.com/lesliesrussell/chezstro")) "Source on GitHub"))))
         (style (@ (global)) "
:root {
  --night: #1b1830; --night-deep: #12101f; --night-rule: #2f2a4d;
  --amber: #ffb454; --amber-deep: #a85a00;
  --paper: #f5f4f9; --panel: #ffffff; --ink: #1d1a2e; --muted: #5d5a70; --rule: #dedbea;
  --link: #a14f00;
  --serif: 'Iowan Old Style', 'Palatino Linotype', Palatino, 'Book Antiqua', 'URW Palladio L', P052, Georgia, serif;
  --sans: ui-sans-serif, system-ui, -apple-system, 'Segoe UI', sans-serif;
  --mono: ui-monospace, 'SF Mono', Menlo, Consolas, monospace;
  font-family: var(--sans); line-height: 1.6; color: var(--ink); background: var(--paper);
}
@media (prefers-color-scheme: dark) {
  :root { --paper: #110f1c; --panel: #18152a; --ink: #ebe9f4; --muted: #a4a0b8; --rule: #29253f; --link: #ffb454; }
}
* { box-sizing: border-box; }
body { margin: 0; }
a { color: var(--link); text-underline-offset: 0.2em; }
:focus-visible { outline: 2px solid var(--amber); outline-offset: 3px; border-radius: 3px; }
.skip { position: absolute; left: -999px; top: 0.5rem; padding: 0.5rem 0.8rem; background: var(--amber); color: var(--night); z-index: 9; }
.skip:focus { left: 0.5rem; }
.logo { display: inline-grid; place-items: center; width: 1.8rem; height: 1.8rem; border-radius: 7px; background: var(--night); color: var(--amber);
        box-shadow: inset 0 0 0 1px var(--night-rule); font-family: Georgia, serif; font-weight: 400; }
.bar { background: var(--night); color: #f3f0e8; }
.bar-inner, .foot-inner { display: flex; align-items: center; justify-content: space-between; gap: 1rem; max-width: 76rem; margin: 0 auto; padding: 0 1.5rem; }
.bar-inner { height: 3.75rem; }
.brand { display: flex; align-items: center; gap: 0.6rem; color: inherit; text-decoration: none; font-weight: 650; font-size: 1.05rem; }
.bar nav, .foot nav { display: flex; gap: 1.5rem; }
.bar nav a { color: #d9d4ea; text-decoration: none; font-size: 0.95rem; }
.bar nav a:hover { color: var(--amber); }
.foot { border-top: 1px solid var(--rule); color: var(--muted); font-size: 0.9rem; }
.foot-inner { padding: 2rem 1.5rem 3rem; flex-wrap: wrap; }
.foot p { display: flex; align-items: center; gap: 0.75rem; margin: 0; }
.foot nav { flex-wrap: wrap; }
.foot nav a { color: var(--muted); }
.foot nav a:hover { color: var(--link); }
")))))
