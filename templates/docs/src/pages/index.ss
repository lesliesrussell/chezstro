;; chezstro-r4d.1
;; The landing page: a short pitch and one card per doc.
`(Layout (@ (title ,(config-ref 'title "Docs")))
   (section (@ (class "hero"))
     (h1 ,(config-ref 'title "Docs"))
     (p (@ (class "lead")) "Documentation written in Markdown, built with chezstro. "
        "Add a file to " (code "src/content/docs/") " and it appears in the sidebar.")
     ,(let ([first (car (docs-in-order))])
        `(a (@ (class "start") (href ,(doc-href first))) "Start reading: " ,(entry-ref first 'title) " →")))
   (div (@ (class "cards"))
     ,@(map (lambda (e)
              `(a (@ (class "card") (href ,(doc-href e)))
                  (span ,(entry-ref e 'section))
                  (strong ,(entry-ref e 'title))
                  (p ,(entry-ref e 'description))))
            (docs-in-order)))
   (style "
.hero { padding: 1.5rem 0 1rem; }
.lead { font-size: 1.2rem; color: var(--muted); max-width: 38rem; }
.start { display: inline-block; margin-top: 0.5rem; padding: 0.6rem 1rem; border-radius: 8px; background: var(--ink); color: var(--paper); text-decoration: none; font-weight: 600; }
.cards { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 15rem), 1fr)); gap: 1rem; margin-top: 2rem; }
.card { display: flex; flex-direction: column; padding: 1rem 1.15rem; border: 1px solid var(--rule); border-radius: 12px; background: var(--panel); color: var(--ink); text-decoration: none; }
.card:hover { border-color: var(--accent); }
.card span { font-size: 0.75rem; text-transform: uppercase; letter-spacing: 0.08em; color: var(--accent); }
.card p { margin: 0.3rem 0 0; color: var(--muted); font-size: 0.93rem; }
"))
