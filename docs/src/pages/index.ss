;; chezstro-vcg.2
;; The landing page: the pitch, a sample page, and the docs by section.
(define sections (config-ref 'sections '()))
(define docs (docs-in-order))

`(Layout (@ (title ,(config-ref 'title "Docs"))
            (description "An Astro-style static site generator written in Chez Scheme."))
   (section (@ (class "hero"))
     (h1 "Websites in Scheme")
     (p (@ (class "lead"))
        "chezstro is an Astro-style static site generator written in Chez Scheme. "
        "Pages are S-expressions, components are procedures, and pages ship no JavaScript "
        "unless they use an interactive island.")
     (a (@ (class "start") (href ,(href "/docs/quick-start/"))) "Get started →"))
   ,(md "```scheme title=\"src/pages/index.ss\"
(define posts (sort-by 'date (get-collection \"blog\") string>?))

`(Base (@ (title \"Home\"))
   (h1 \"Hello from Scheme\")
   (ul ,@(map (lambda (p) `(PostCard (@ (post ,p)))) posts)))
```")
   ,@(map (lambda (name)
            `(section (@ (class "home-group"))
               (h2 ,name)
               (div (@ (class "cards"))
                 ,@(map (lambda (e)
                          `(a (@ (class "card") (href ,(doc-href e)))
                              (strong ,(entry-ref e 'title))
                              (p ,(entry-ref e 'description))))
                        (filter (lambda (e) (string=? (entry-ref e 'section) name)) docs)))))
          sections)
   (style "
.hero { padding: 1.5rem 0 1rem; }
.hero h1 { font-size: 2.6rem; margin: 0 0 0.5rem; }
.lead { font-size: 1.2rem; color: var(--muted); max-width: 40rem; }
.start { display: inline-block; margin: 0.5rem 0 1.5rem; padding: 0.6rem 1rem; border-radius: 8px; background: var(--ink); color: var(--paper); text-decoration: none; font-weight: 600; }
.home-group h2 { font-size: 0.8rem; text-transform: uppercase; letter-spacing: 0.1em; color: var(--accent); margin: 2.5rem 0 0.75rem; }
.cards { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 15rem), 1fr)); gap: 1rem; }
.card { display: flex; flex-direction: column; padding: 1rem 1.15rem; border: 1px solid var(--rule); border-radius: 12px; background: var(--panel); color: var(--ink); text-decoration: none; }
.card:hover { border-color: var(--accent); }
.card p { margin: 0.3rem 0 0; color: var(--muted); font-size: 0.93rem; }
"))
