;; chezstro-vcg.7
;; The landing page: the pitch, install, sample code, what's built in, the
;; Astro mapping, and every doc by section.
(define sections (config-ref 'sections '()))
(define docs (docs-in-order))
(define repo "https://github.com/lesliesrussell/chezstro")
(define (doc slug)
  (href (string-append "/docs/" slug (if (memv #\# (string->list slug)) "" "/"))))

;; Each group: a heading and (title doc-slug what-it-does) rows, all
;; described in the docs they link to.
(define features
  '(("Content"
     ("Content collections" "content-collections" "Typed collections of Markdown entries, with frontmatter checked against a schema.")
     ("Markdown, MDX and Markdoc" "mdx" "Components and Scheme expressions inside Markdown, or Markdoc's tags mapped to your components.")
     ("Images" "images" "Image and Picture resize and convert at build time.")
     ("Fonts" "fonts" "Self-hosted from Google Fonts or your own files, preloaded, behind a CSS variable.")
     ("Internationalization" "i18n" "Locales, localized routes and fallbacks."))
    ("Interactivity"
     ("Framework islands" "framework-islands" "React, Preact, Vue, Svelte and Solid, rendered on the server and hydrated on load, idle, visible or a media query.")
     ("Scheme islands" "scheme-islands" "Islands written in Scheme: Chez renders them on the server and chez-wasm runs them in the browser.")
     ("View transitions" "view-transitions" "Native cross-document transitions, or a client router with prefetch.")
     ("Prefetch" "prefetch" "Fetch the pages links point to on hover, tap, in view or at load."))
    ("Server"
     ("On-demand rendering" "on-demand-rendering" "Pages rendered per request, endpoints and cookies, on a production server with keep-alive and gzip.")
     ("Server islands" "server-islands" "Part of a static page rendered later, per visitor, with encrypted props.")
     ("Actions" "actions" "Server functions called from forms and scripts, with checked input.")
     ("Sessions and middleware" "sessions" "Per-visitor state kept on the server, and code that runs around every request."))
    ("Tooling"
     ("Dev toolbar" "cli/#the-dev-toolbar" "Live reload, plus an audit that checks each page against Astro's accessibility and performance rules.")
     ("chezstro check" "cli/#what-check-reads" "Undefined names, unknown component props, broken links, missing anchors and missing alt text, before you deploy.")
     ("Container API" "container-api" "Render components and pages outside a build, for tests and other servers.")
     ("Content Security Policy" "content-security-policy" "A policy for every built page, with hashes of its inline scripts and styles."))))

;; Astro on the left, chezstro on the right; from the Coming from Astro doc.
(define astro-rows
  '(("src/pages/about.astro" "src/pages/about.ss")
    ("<Card title=\"x\" />" "(Card (@ (title \"x\")))")
    ("<slot />" "(slot)")
    ("getCollection(\"blog\")" "(get-collection \"blog\")")
    ("Astro.props.title" "(prop 'title)")
    ("client:visible" "(client \"visible\")")
    ("server:defer" "(server-island (@ (component \"Avatar\")))")))

`(Landing (@ (title "chezstro: websites in Scheme")
             (description "chezstro is an Astro-style static site generator written in Chez Scheme. Pages are S-expressions, components are procedures, and pages ship no JavaScript unless they use an island."))
   (section (@ (class "hero"))
     (div (@ (class "wrap hero-grid"))
       (div (@ (class "pitch"))
         (h1 (@ (class "sexp"))
           (span (@ (class "paren open") (aria-hidden "true")) "(")
           "Websites" (br) "in Scheme"
           (span (@ (class "paren") (aria-hidden "true")) ")"))
         (p (@ (class "lead"))
            "chezstro is an Astro-style static site generator written in Chez Scheme. "
            "Pages are S-expressions, components are procedures, and a page ships no "
            "JavaScript unless it uses an island.")
         (div (@ (class "ctas"))
           (a (@ (class "btn primary") (href ,(doc "quick-start"))) "Read the quick start")
           (a (@ (class "btn ghost") (href ,repo)) "View on GitHub"))
         (p (@ (class "needs")) "All it needs is Chez Scheme 10."))
       (div (@ (class "hero-code"))
         ,(md "```scheme title=\"src/pages/index.ss\"
(define posts
  (sort-by 'date (get-collection \"blog\") string>?))

`(Base (@ (title \"Home\"))
   (h1 \"Hello from Scheme\")
   (island (@ (component \"Counter\")
              (client \"visible\")
              (props ((start . 3)))))
   (ul ,@(map (lambda (p) `(PostCard (@ (post ,p))))
              posts)))
```"))))

   (section (@ (class "install") (aria-labelledby "install"))
     (div (@ (class "wrap"))
       (h2 (@ (id "install")) "Install")
       (ol (@ (class "steps"))
         (li (code (span (@ (class "prompt") (aria-hidden "true")) "$ ") "brew install lesliesrussell/chezstro/chezstro")
             (p "Install chezstro from its Homebrew tap."))
         (li (code (span (@ (class "prompt") (aria-hidden "true")) "$ ") "chezstro new my-site")
             (p "Start from a template: basics, blog, docs, minimal or ssr."))
         (li (code (span (@ (class "prompt") (aria-hidden "true")) "$ ") "chezstro dev my-site")
             (p "Serve it on 127.0.0.1:4321, rebuilt and reloaded on every save.")))))

   (section (@ (class "ideas wrap") (aria-labelledby "ideas"))
     (h2 (@ (id "ideas") (class "visually-hidden")) "How it works")
     (div (@ (class "idea"))
       (h3 "Components are procedures")
       (p "A component takes its props as arguments and returns markup. Its "
          (code "style") " is scoped to it, and "
          (code "(slot)") " is where its children go.")
       ,(md "```scheme title=\"src/components/PostCard.ss\"
(define-component (PostCard post)
  (let ([url (string-append \"/blog/\" (entry-slug post) \"/\")])
    `(li (@ (class \"post-card\"))
       (a (@ (href ,(href url)))
          (h3 ,(entry-ref post 'title)))
       (p ,(entry-ref post 'description \"\"))
       (style \"li { padding: 1rem 0 }  h3 { margin: 0 }\"))))
```"))
     (div (@ (class "idea"))
       (h3 "JavaScript only where a page asks for it")
       (p "Pages are HTML. An island is the exception: here, one written in Scheme, rendered by Chez on the server and run in the browser by "
          (a (@ (href ,(doc "scheme-islands"))) "chez-wasm") ".")
       ,(md "```scheme title=\"src/islands/Counter.ss\"
(define (render props)
  `(div (@ (class \"counter\"))
     (button (@ (type \"button\")) \"+\")
     (output ,(prop props 'start 0))))

(define (mount root props)
  (let ([count (prop props 'start 0)]
        [out (dom-query root \"output\")])
    (dom-on (dom-query root \"button\") \"click\"
      (lambda (event)
        (set! count (+ count 1))
        (dom-text! out (number->string count))))))
```")))

   (section (@ (class "features") (aria-labelledby "features"))
     (div (@ (class "wrap"))
       (h2 (@ (id "features")) "Built in")
       (div (@ (class "feature-groups"))
         ,@(map (lambda (group)
                  `(div (@ (class "group"))
                     (h3 ,(car group))
                     (dl ,@(apply append
                             (map (lambda (f)
                                    `((dt (a (@ (href ,(doc (cadr f)))) ,(car f)))
                                      (dd ,(caddr f))))
                                  (cdr group))))))
                features))))

   (section (@ (class "astro wrap") (aria-labelledby "astro"))
     (div (@ (class "astro-copy"))
       (h2 (@ (id "astro")) "Coming from Astro")
       (p "chezstro follows Astro's model: file-based routes, components with slots and scoped styles, "
          "content collections, islands with the same client directives, and a server when you need one. "
          "What you know carries over; the syntax becomes Scheme.")
       (p (a (@ (href ,(doc "coming-from-astro"))) "See every Astro feature and its counterpart")))
     (table (@ (class "mapping"))
       (thead (tr (th (@ (scope "col")) "Astro") (th (@ (scope "col")) "chezstro")))
       (tbody ,@(map (lambda (row) `(tr (td (code ,(car row))) (td (code ,(cadr row))))) astro-rows))))

   (section (@ (class "contents") (aria-labelledby "contents"))
     (div (@ (class "wrap"))
       (h2 (@ (id "contents")) "The documentation")
       ,@(map (lambda (name)
                `(div (@ (class "toc-section"))
                   (h3 ,name)
                   (ul ,@(map (lambda (e)
                                `(li (a (@ (href ,(doc-href e)))
                                        (strong ,(entry-ref e 'title))
                                        (span ,(entry-ref e 'description)))))
                              (filter (lambda (e) (string=? (entry-ref e 'section) name)) docs)))))
              sections)))

   (style "
.wrap { max-width: 76rem; margin: 0 auto; padding: 0 1.5rem; }
.visually-hidden { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%); white-space: nowrap; }
main h2 { font-family: var(--serif); font-weight: 400; font-size: clamp(1.9rem, 3.4vw, 2.6rem); line-height: 1.1; letter-spacing: -0.01em; margin: 0 0 1.75rem; }

.hero { background: var(--night); color: #f3f0e8; padding: clamp(3rem, 7vw, 6rem) 0 clamp(3.5rem, 7vw, 6rem); overflow: hidden; }
.hero-grid { display: grid; grid-template-columns: minmax(0, 1.05fr) minmax(0, 1fr); gap: clamp(2rem, 5vw, 4.5rem); align-items: center; }
.sexp { position: relative; font-family: var(--serif); font-weight: 400; font-size: clamp(3.4rem, 8.4vw, 7rem); line-height: 0.98; letter-spacing: -0.02em; margin: 0 0 2rem; }
.paren { color: var(--amber); font-weight: 300; font-size: 1.18em; line-height: 0; position: relative; top: 0.05em; }
.paren.open { position: absolute; left: -0.42em; top: 0.5em; }
.lead { font-family: var(--serif); font-size: clamp(1.15rem, 1.7vw, 1.35rem); line-height: 1.55; color: #cfc9e0; max-width: 34rem; margin: 0 0 2rem; }
.ctas { display: flex; flex-wrap: wrap; gap: 0.75rem; }
.btn { display: inline-block; padding: 0.75rem 1.2rem; border-radius: 999px; font-weight: 600; text-decoration: none; }
.btn.primary { background: var(--amber); color: var(--night); }
.btn.primary:hover { background: #ffc677; }
.btn.ghost { color: #f3f0e8; box-shadow: inset 0 0 0 1px #4a4370; }
.btn.ghost:hover { box-shadow: inset 0 0 0 1px var(--amber); color: var(--amber); }
.needs { margin: 1.5rem 0 0; color: #9d97b6; font-size: 0.92rem; }

.hero-code .chz-code-figure, .idea .chz-code-figure { margin: 0; border-radius: 14px; background: var(--night-deep); box-shadow: inset 0 0 0 1px var(--night-rule); overflow: hidden; }
.hero-code .chz-code-figure figcaption, .idea .chz-code-figure figcaption { padding: 0.7rem 1.1rem; color: #8e88a8; border-bottom: 1px solid var(--night-rule); }
.hero-code .chz-code, .idea .chz-code { background: transparent; color: #e9e5f5; border-radius: 0; padding: 1.1rem 1.2rem 1.3rem; font-size: 0.88rem; line-height: 1.65; }
.hero-code .chz-code { font-size: 0.95rem; }
.hero-code .chz-code .u, .idea .chz-code .u { color: #6f6890; }
.hero-code .chz-code .k, .idea .chz-code .k { color: #ffb454; }
.hero-code .chz-code .f, .idea .chz-code .f, .hero-code .chz-code .a, .idea .chz-code .a { color: #f3d9a4; }
.hero-code .chz-code .s, .idea .chz-code .s { color: #a9d8a0; }
.hero-code .chz-code .n, .idea .chz-code .n { color: #f08f6a; }
.hero-code .chz-code .o, .idea .chz-code .o, .hero-code .chz-code .p, .idea .chz-code .p { color: #c79bf2; }
.hero-code .chz-code .c, .idea .chz-code .c { color: #7d7799; }
.hero-code .chz-code .b, .idea .chz-code .b, .hero-code .chz-code .v, .idea .chz-code .v, .hero-code .chz-code .l, .idea .chz-code .l { color: #9ec3f0; }

.install { border-bottom: 1px solid var(--rule); padding: 3.5rem 0; }
.install h2 { font-size: 1.6rem; margin-bottom: 1.25rem; }
.steps { list-style: none; margin: 0; padding: 0; display: grid; grid-template-columns: minmax(0, 1.5fr) minmax(0, 1fr) minmax(0, 1fr); gap: 1.5rem; counter-reset: step; }
.steps li { counter-increment: step; min-width: 0; }
.steps code { display: block; padding: 0.85rem 1rem; border-radius: 10px; background: var(--night); color: #f3f0e8; font-family: var(--mono); font-size: 0.88rem; overflow-x: auto; white-space: nowrap; }
.steps .prompt { color: var(--amber); }
.steps p { margin: 0.6rem 0 0; color: var(--muted); font-size: 0.93rem; }
.steps p::before { content: counter(step) '. '; color: var(--ink); font-weight: 600; }

.ideas { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: clamp(2rem, 4vw, 3.5rem); padding-top: 4.5rem; padding-bottom: 4.5rem; }
.idea { min-width: 0; }
.idea h3 { font-family: var(--serif); font-weight: 400; font-size: 1.7rem; line-height: 1.15; margin: 0 0 0.6rem; }
.idea > p { color: var(--muted); max-width: 34rem; margin: 0 0 1.4rem; }
main :not(pre) > code { font-family: var(--mono); font-size: 0.88em; background: color-mix(in srgb, var(--rule) 60%, transparent); padding: 0.1em 0.35em; border-radius: 4px; }

.features { background: var(--panel); border-block: 1px solid var(--rule); padding: 4.5rem 0; }
.feature-groups { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 2.5rem 2rem; }
.group h3 { font-size: 0.95rem; color: var(--amber-deep); margin: 0 0 1rem; padding-bottom: 0.6rem; border-bottom: 2px solid var(--amber); }
.group dl { margin: 0; }
.group dt { font-weight: 650; margin-top: 1.1rem; }
.group dt:first-child { margin-top: 0; }
.group dt a { color: var(--ink); text-decoration: none; }
.group dt a:hover { color: var(--link); text-decoration: underline; }
.group dd { margin: 0.2rem 0 0; color: var(--muted); font-size: 0.92rem; line-height: 1.5; }

.astro { display: grid; grid-template-columns: minmax(0, 0.9fr) minmax(0, 1.1fr); gap: clamp(2rem, 5vw, 4rem); align-items: start; padding-top: 5rem; padding-bottom: 5rem; }
.astro-copy p { color: var(--muted); max-width: 32rem; }
.astro-copy a { font-weight: 600; }
.mapping { width: 100%; border-collapse: collapse; font-size: 0.9rem; }
.mapping th { text-align: left; font-weight: 600; color: var(--muted); padding: 0 0.75rem 0.6rem; border-bottom: 2px solid var(--ink); }
.mapping td { padding: 0.65rem 0.75rem; border-bottom: 1px solid var(--rule); vertical-align: top; }
.mapping td:first-child code { opacity: 0.75; }
.mapping td code { background: none; padding: 0; overflow-wrap: anywhere; }

.contents { border-top: 1px solid var(--rule); padding: 4.5rem 0 5rem; }
.toc-section { display: grid; grid-template-columns: 11rem minmax(0, 1fr); gap: 1.5rem; padding: 1.5rem 0; border-top: 1px solid var(--rule); }
.toc-section h3 { font-family: var(--serif); font-weight: 400; font-size: 1.3rem; margin: 0; }
.toc-section ul { list-style: none; margin: 0; padding: 0; display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 15rem), 1fr)); gap: 0.4rem 1.5rem; }
.toc-section a { display: block; padding: 0.45rem 0.6rem; margin: 0 -0.6rem; border-radius: 8px; text-decoration: none; }
.toc-section a:hover { background: var(--panel); box-shadow: inset 0 0 0 1px var(--rule); }
.toc-section strong { display: block; color: var(--ink); font-weight: 600; }
.toc-section span { display: block; color: var(--muted); font-size: 0.86rem; line-height: 1.45; }

@media (prefers-color-scheme: dark) {
  .group h3 { color: var(--amber); }
  .steps code { background: var(--panel); box-shadow: inset 0 0 0 1px var(--rule); }
  .features { background: #151226; }
}
@media (max-width: 62rem) {
  .hero-grid, .ideas, .astro { grid-template-columns: minmax(0, 1fr); }
  .feature-groups { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  .steps { grid-template-columns: minmax(0, 1fr); }
}
@media (max-width: 40rem) {
  .feature-groups { grid-template-columns: minmax(0, 1fr); }
  .toc-section { grid-template-columns: minmax(0, 1fr); gap: 0.75rem; }
  .paren.open { position: static; }
  .hero-code .chz-code { font-size: 0.82rem; }
  .steps code { white-space: normal; overflow-wrap: anywhere; }
  .mapping { font-size: 0.8rem; }
  .mapping th, .mapping td { padding-inline: 0.4rem; }
}
"))
