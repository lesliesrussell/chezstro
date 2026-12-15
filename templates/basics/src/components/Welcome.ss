;; chezstro-r4d.1
;; The welcome page you see after `chezstro new`. It's an ordinary component:
;; read it to see how pages are written, then delete it and remove (Welcome)
;; from src/pages/index.ss.

(define chez-version
  (let* ([v (scheme-version)] [pre "Chez Scheme Version "])
    (if (and (> (string-length v) (string-length pre))
             (string=? (substring v 0 (string-length pre)) pre))
        (substring v (string-length pre) (string-length v))
        v)))

;; One row of the project tour.
(define-component (TourItem path)
  `(li (@ (class "tour-item"))
     (code (@ (class "tour-path")) ,path)
     (span (@ (class "tour-text")) (slot))
     (style "
.tour-item { display: flex; flex-direction: column; padding: 0.6rem 0; border-bottom: 1px dashed var(--rule); }
.tour-path { align-self: flex-start; font-weight: 600; color: var(--accent-2); }
.tour-text { color: var(--muted); font-size: 0.95rem; }
")))

;; A "try this next" card: a title, a sentence, and a snippet.
(define-component (NextStep title file lang code)
  `(article (@ (class "step"))
     (h3 ,title)
     (p (slot))
     (Code (@ (lang ,lang) (code ,code) (meta ,(string-append "title=\"" file "\""))))
     (style "
.step { min-width: 0; background: white; border: 1px solid var(--rule); border-radius: 16px; padding: 1.25rem; display: flex; flex-direction: column; }
.step h3 { margin: 0 0 0.35rem; font-size: 1.05rem; }
.step p { margin: 0 0 0.9rem; color: var(--muted); font-size: 0.95rem; }
.step pre { font-size: 0.85rem; }
")))

(define-component (Welcome)
  `(div (@ (class "welcome"))
     (header (@ (class "hero"))
       (div (@ (class "mark") (aria-hidden "true"))
         (span (@ (class "paren")) "(") (span (@ (class "lambda")) "λ") (span (@ (class "paren")) ")"))
       (p (@ (class "eyebrow")) "Your site is ready")
       (h1 "Welcome to " (span (@ (class "site-name")) ,(config-ref 'title "chezstro")))
       (p (@ (class "lede"))
          "To get started, open " (code "src/pages/index.ss") ". "
          "Every file in " (code "src/pages/") " is a route, written as S-expressions "
          "and rendered to plain HTML at build time.")
       (nav (@ (class "actions"))
         (a (@ (class "button primary") (href ,(href "/markdown-page/"))) "See a Markdown page")
         (a (@ (class "button") (href "https://cisco.github.io/ChezScheme/")) "Chez Scheme")))

     (section (@ (class "panel") (id "tour"))
       (h2 "Where things live")
       (ul (@ (class "tour"))
         (TourItem (@ (path "chezstro.config.ss")) "Site settings: title, site URL, base path, redirects, i18n, integrations.")
         (TourItem (@ (path "src/pages/")) "Routes. " (code "about.ss") " → " (code "/about/") ", " (code "blog/[slug].ss") " → one page per entry.")
         (TourItem (@ (path "src/layouts/")) "Page shells such as " (code "Layout") ". Loaded before every page.")
         (TourItem (@ (path "src/components/")) "Reusable pieces defined with " (code "define-component") ", used like tags.")
         (TourItem (@ (path "src/content/")) "Markdown collections with typed schemas, read with " (code "get-collection") ".")
         (TourItem (@ (path "src/islands/")) "The only client JavaScript: interactive islands, hydrated on load, idle or visible.")
         (TourItem (@ (path "src/assets/")) "Images resized to AVIF, WebP and JPEG by " (code "Image") " and " (code "Picture") ".")
         (TourItem (@ (path "public/")) "Copied to the output as is: favicons, fonts, robots.txt.")))

     (section (@ (class "panel") (id "commands"))
       (h2 "Commands")
       (table (@ (class "commands"))
         (tbody
           (tr (td (code "chezstro dev")) (td "Serve on " (code "localhost:4321") ", rebuild on save, reload the browser."))
           (tr (td (code "chezstro build")) (td "Write the finished site to " (code "dist/") "."))
           (tr (td (code "chezstro preview")) (td "Serve " (code "dist/") " exactly as built."))
           (tr (td (code "chezstro check")) (td "Find broken links, missing anchors and images without alt text."))
           (tr (td (code "chezstro routes")) (td "List every route and the file behind it."))
           (tr (td (code "chezstro add sitemap")) (td "Turn on an integration in your config."))
           (tr (td (code "chezstro serve")) (td "Run in production, including pages rendered on demand.")))))

     (section (@ (id "next"))
       (h2 "Try this next")
       (div (@ (class "steps"))
         (NextStep (@ (title "Add a page") (file "src/pages/hello.ss") (lang "scheme")
                      (code "`(Layout (@ (title \"Hello\"))\n   (h1 \"Hello, \" (em \"Scheme\")))"))
           "Make a file, and it's a route at " (code "/hello/") ". The last value in the file is the page.")
         (NextStep (@ (title "Make a component") (file "src/components/Card.ss") (lang "scheme")
                      (code "(define-component (Card title [href \"#\"])\n  `(a (@ (class \"card\") (href ,href))\n     (h3 ,title) (slot)\n     (style \".card { color: teal }\")))"))
           "Components take attributes as arguments. A " (code "style") " inside one is scoped to it.")
         (NextStep (@ (title "Add an island") (file "src/pages/index.ss") (lang "scheme")
                      (code "(island (@ (component \"Counter\")\n          (client \"visible\")\n          (props ((start . 3)))))"))
           "Write " (code "src/islands/Counter.js") ". Only pages with islands load JavaScript.")
         (NextStep (@ (title "Render on demand") (file "src/pages/api/now.json.ss") (lang "scheme")
                      (code "(define prerender #f)\n(response (json->string\n           `((now . ,(date-and-time))))\n          200 '((\"Content-Type\" . \"application/json\")))"))
           "Opt a page out of the static build and it runs for each request under " (code "chezstro serve") ".")))

     (section (@ (class "panel learn") (id "learn"))
       (h2 "Learn more")
       (ul (@ (class "links"))
         (li (strong "The chezstro README")
             (span "Every feature, mapped from Astro. It's in your chezstro folder; "
                   (code "chezstro info") " prints where."))
         (li (a (@ (href "https://scheme.com/tspl4/")) "The Scheme Programming Language")
             (span "R. Kent Dybvig's book, free online. The best way in."))
         (li (a (@ (href "https://cisco.github.io/ChezScheme/csug10.0/csug.html")) "Chez Scheme User's Guide")
             (span "Everything beyond R6RS: records, FFI, threads, the expander."))
         (li (a (@ (href "https://github.com/cisco/ChezScheme")) "Chez Scheme on GitHub")
             (span "Source, releases and issues."))
         (li (a (@ (href "https://okmij.org/ftp/Scheme/SXML.html")) "SXML")
             (span "The markup-as-lists notation chezstro pages are written in."))))

     (footer (@ (class "status"))
       "Built with Chez Scheme " ,chez-version ". This page ships no JavaScript.")

     (style "
.welcome { max-width: 68rem; margin: 0 auto; padding: 4rem 1.5rem 3rem; }
.hero { text-align: center; padding-bottom: 2.5rem; }
.mark { font-family: Georgia, 'Iowan Old Style', serif; font-size: 5.5rem; line-height: 1; margin-bottom: 1rem; }
.paren { color: var(--rule); font-weight: 300; }
.lambda { display: inline-block; margin: 0 0.08em;
  background: linear-gradient(135deg, var(--accent), var(--accent-2));
  -webkit-background-clip: text; background-clip: text; color: transparent; }
.eyebrow { text-transform: uppercase; letter-spacing: 0.14em; font-size: 0.78rem; font-weight: 600; color: var(--muted); margin: 0; }
h1 { font-size: clamp(2.2rem, 5vw, 3.4rem); line-height: 1.1; margin: 0.4rem 0 1rem; letter-spacing: -0.02em; }
.site-name { color: var(--accent); }
.lede { max-width: 40rem; margin: 0 auto 1.75rem; font-size: 1.15rem; color: var(--muted); }
.actions { display: flex; flex-wrap: wrap; gap: 0.75rem; justify-content: center; }
.button { display: inline-block; padding: 0.65rem 1.15rem; border-radius: 10px; border: 1px solid var(--rule);
  background: white; color: var(--ink); text-decoration: none; font-weight: 600; }
.button:hover { border-color: var(--accent); }
.button.primary { background: var(--ink); border-color: var(--ink); color: var(--paper); }
.button.primary:hover { background: var(--accent); border-color: var(--accent); }
section { margin-top: 2.5rem; }
h2 { font-size: 1.35rem; margin: 0 0 1rem; }
.panel { background: white; border: 1px solid var(--rule); border-radius: 16px; padding: 1.5rem 1.75rem; }
.tour { list-style: none; padding: 0; margin: 0; display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 18rem), 1fr)); gap: 0.25rem 2rem; }
.commands { width: 100%; border-collapse: collapse; }
.commands td { padding: 0.55rem 0.5rem; border-bottom: 1px solid var(--rule); vertical-align: top; }
.commands tr:last-child td { border-bottom: 0; }
.commands td:first-child { white-space: nowrap; width: 1%; padding-right: 1.5rem; }
.steps { display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 26rem), 1fr)); gap: 1rem; }
.links { list-style: none; padding: 0; margin: 0; display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 14rem), 1fr)); gap: 1rem 2rem; }
.links a { font-weight: 600; }
.links span { display: block; color: var(--muted); font-size: 0.93rem; }
.status { margin-top: 3rem; text-align: center; color: var(--muted); font-size: 0.88rem; }
@media (max-width: 40rem) {
  .welcome { padding: 2.5rem 1rem 2rem; }
  .panel { padding: 1.25rem 1rem; }
  h1 { overflow-wrap: anywhere; }
  .mark { font-size: 4rem; }
  .commands td:first-child { white-space: normal; }
}
")))
