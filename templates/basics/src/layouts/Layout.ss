;; chezstro-r4d.1
;; The page shell. Every page wraps its content in (Layout (@ (title "..."))).
;; Markdown pages pick it with `layout: Layout` in their frontmatter.
(define-component (Layout title [description #f])
  (let ([site (config-ref 'title "chezstro")])
    `(html (@ (lang "en"))
       (head
         (meta (@ (charset "utf-8")))
         (meta (@ (name "viewport") (content "width=device-width, initial-scale=1")))
         (title ,(if (and title (not (string=? title site))) (string-append title " · " site) site))
         (meta (@ (name "description") (content ,(or description (string-append site ", built with chezstro.")))))
         (link (@ (rel "icon") (type "image/svg+xml") (href ,(href "/favicon.svg"))))
         (slot (@ (name "head"))))
       (body (slot)
         (style (@ (global)) "
:root { color-scheme: light; --ink: #1b1830; --muted: #5d5873; --paper: #fbf9f4; --rule: #e7e2d6;
        --accent: #c2410c; --accent-2: #7c3aed; --code-bg: #f1ede4;
        font-family: ui-sans-serif, system-ui, -apple-system, 'Segoe UI', sans-serif;
        line-height: 1.6; color: var(--ink); background: var(--paper); }
* { box-sizing: border-box; }
body { margin: 0; }
a { color: var(--accent); text-underline-offset: 0.18em; }
code, pre, kbd { font-family: ui-monospace, 'SF Mono', Menlo, Consolas, monospace; font-size: 0.9em; }
:not(pre) > code { background: var(--code-bg); padding: 0.1em 0.35em; border-radius: 4px; }
.prose { max-width: 42rem; margin: 0 auto; padding: 3rem 1.25rem 5rem; }
.prose h1 { font-size: 2.3rem; line-height: 1.15; }
")))))
