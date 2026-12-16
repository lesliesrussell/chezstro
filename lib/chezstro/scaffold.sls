#!chezscheme
;; chezstro-r4d.2
;; Project scaffolding for `chezstro new`: template lookup (built-in names,
;; local paths, git repositories), the file plan, and personalisation
;; (title, README.md, AGENTS.md, .gitignore).
(library (chezstro scaffold)
  (export builtin-templates builtin-template-dir parse-git-spec
          title-from-dir set-config-title readme-text agents-text
          plan-project apply-plan! template-files shell-quote
          known-additions config-add-items add-integration  ; chezstro-r4d.3
          template-symlinks)  ; chezstro-r4d.8
  (import (chezscheme) (chezstro util)
          (only (chezstro assets) tailwind-v4-import?))   ; chezstro-ui2.1

  ;; name, location under CHEZSTRO_HOME, one-line description
  (define builtin-templates
    '(("basics"  "templates/basics"  "A welcome page that tours the project (recommended)")
      ("blog"    "examples/blog"     "Blog with collections, tags, RSS, islands and i18n")
      ("docs"    "templates/docs"    "Documentation site with a sidebar and table of contents")
      ("minimal" "templates/minimal" "One empty page")
      ("ssr"     "templates/ssr"     "Server-rendered app: forms, cookies, a JSON endpoint")))

  (define (builtin-template-dir home name)
    (let ([t (assoc name builtin-templates)])
      (and t (path-join home (cadr t)))))

  ;; "user/repo", "user/repo/sub/dir#ref", "github:user/repo", "gitlab:...",
  ;; "bitbucket:...", or a full https:// / git@ URL with an optional #ref.
  ;; Returns (url ref subdir) with #f for absent parts, or #f if s isn't one.
  (define (parse-git-spec s)
    (define (split-ref s)
      (let ([i (string-index s #\#)])
        (if i (values (substring s 0 i) (substring s (+ i 1) (string-length s))) (values s #f))))
    (define (host-spec host rest)
      (let-values ([(path ref) (split-ref rest)])
        (let ([parts (filter (lambda (p) (not (string=? p ""))) (string-split path #\/))])
          (and (>= (length parts) 2)
               (for-all safe-part? parts)
               (list (string-append "https://" host "/" (car parts) "/" (cadr parts) ".git")
                     (and ref (not (string=? ref "")) ref)
                     (and (> (length parts) 2) (string-join (cddr parts) "/")))))))
    (define (safe-part? p)
      (and (not (member p '("." "..")))
           (for-all (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\- #\_ #\.)))) (string->list p))))
    (cond
      [(string-prefix? "github:" s) (host-spec "github.com" (substring s 7 (string-length s)))]
      [(string-prefix? "gitlab:" s) (host-spec "gitlab.com" (substring s 7 (string-length s)))]
      [(string-prefix? "bitbucket:" s) (host-spec "bitbucket.org" (substring s 10 (string-length s)))]
      [(or (string-prefix? "https://" s) (string-prefix? "git@" s) (string-prefix? "ssh://" s) (string-prefix? "file://" s))
       (let-values ([(url ref) (split-ref s)])
         (list url (and ref (not (string=? ref "")) ref) #f))]
      [(or (string-prefix? "." s) (string-prefix? "/" s) (string-prefix? "~" s)) #f]
      [(string-index s #\/) (host-spec "github.com" s)]
      [else #f]))

  ;; "my-cool_site" -> "My cool site"
  (define (title-from-dir dir)
    (let* ([segs (filter (lambda (p) (not (string=? p ""))) (string-split dir #\/))]
           [base (if (null? segs) "site" (list-ref segs (- (length segs) 1)))]
           [words (list->string (map (lambda (c) (if (memv c '(#\- #\_ #\.)) #\space c)) (string->list base)))]
           [t (string-trim words)])
      (if (string=? t "")
          "My site"
          (string-append (string (char-upcase (string-ref t 0))) (substring t 1 (string-length t))))))

  ;; Replace the string in the config's (title . "...") entry, leaving the rest
  ;; of the file (comments, layout) untouched. Returns #f if there's no title.
  (define (set-config-title text title)
    (let ([i (string-contains text "(title . \"")])
      (and i
           (let* ([start (+ i (string-length "(title . "))]
                  [end (let loop ([j (+ start 1)])
                         (cond [(>= j (string-length text)) #f]
                               [(char=? (string-ref text j) #\\) (loop (+ j 2))]
                               [(char=? (string-ref text j) #\") (+ j 1)]
                               [else (loop (+ j 1))]))])
             (and end
                  (string-append (substring text 0 start)
                                 (format "~s" title)
                                 (substring text end (string-length text))))))))

  (define (readme-text title template)
    (string-append
      "# " title "\n\n"
      "Built with chezstro, an Astro-style site generator written in\n"
      "[Chez Scheme](https://cisco.github.io/ChezScheme/), from the `" template "` template.\n\n"
      "## Commands\n\n"
      "| Command | What it does |\n"
      "|---|---|\n"
      "| `chezstro dev` | Serve on http://localhost:4321 with rebuild-on-save and live reload |\n"
      "| `chezstro build` | Build the site into `dist/` |\n"
      "| `chezstro preview` | Serve the built `dist/` |\n"
      "| `chezstro check` | Report broken links, missing anchors and images without alt text |\n"
      "| `chezstro routes` | List every route and the file behind it |\n"
      "| `chezstro serve` | Production server, including pages rendered on demand |\n\n"
      "## Project layout\n\n"
      "```\n"
      "chezstro.config.ss   site settings\n"
      "public/              copied to the output as is\n"
      "src/pages/           routes: each file is a page\n"
      "src/layouts/         page shells (components)\n"
      "src/components/      components, used like tags\n"
      "src/content/         Markdown collections and their schemas\n"
      "```\n\n"
      "## Learn more\n\n"
      "- The chezstro README, in the chezstro folder (`chezstro info` prints where)\n"
      "- [The Scheme Programming Language](https://scheme.com/tspl4/)\n"
      "- [Chez Scheme User's Guide](https://cisco.github.io/ChezScheme/csug10.0/csug.html)\n"))

  (define (agents-text title)
    (string-append
      "# " title ": notes for AI agents\n\n"
      "This is a chezstro site: an Astro-style static site generator written in Chez Scheme.\n\n"
      "## Commands\n\n"
      "- `chezstro dev` serves the site with live reload (port 4321). Don't start a second one.\n"
      "- `chezstro build` writes `dist/`. Never edit `dist/` by hand; it is deleted on every build.\n"
      "- `chezstro check` builds to a scratch directory and reports broken links, missing\n"
      "  anchors and images without alt text. Run it before you call a change done.\n"
      "- `chezstro routes` lists routes; `chezstro info` prints versions and where the\n"
      "  chezstro README (the full reference) lives.\n\n"
      "## How pages work\n\n"
      "- Pages in `src/pages/` are Scheme files evaluated top to bottom; the last value is the\n"
      "  page as SXML: `(tag (@ (attr \"value\")) child ...)`. Strings are escaped.\n"
      "- Components live in `src/layouts/` and `src/components/`, defined with\n"
      "  `(define-component (Name arg [arg default]) body)` and used as `(Name (@ (arg x)) children)`.\n"
      "  `(slot)` places children. A `(style \"...\")` in a component is scoped to it.\n"
      "- Use `(href \"/path/\")` for internal links so the configured `base` is applied.\n"
      "- Markdown collections live in `src/content/<name>/`; schemas in `src/content/config.ss`.\n"
      "- `(define prerender #f)` renders a page per request under `chezstro serve`.\n"
      "- Images go in `src/assets/` and are used with `(Image (@ (src \"x.jpg\") (alt \"...\")))`.\n"))

  ;; Files of a template, relative, minus build output, caches, VCS data and
  ;; dotfiles (except .gitignore and .dockerignore).
  (define (template-files dir)
    (filter (lambda (rel)
              (let ([segs (string-split rel #\/)])
                (not (or (member (car segs) '("dist" ".chezstro-cache" ".git" "node_modules"))
                         (exists (lambda (s) (and (string-prefix? "." s) (not (member s '(".gitignore" ".dockerignore"))))) segs)))))
            (let-values ([(files links) (directory-walk/no-links dir)]) files)))  ; chezstro-r4d.8

  ;; chezstro-r4d.8: symbolic links in a template are never copied or followed
  (define (template-symlinks dir)
    (let-values ([(files links) (directory-walk/no-links dir)]) links))

  ;; The plan: a list of (rel 'copy abs-source) and (rel 'write string).
  ;; options: alist with title, template (display name), no-ai.
  (define (plan-project template-dir options)
    (let* ([title (alist-ref options 'title "My site")]
           [files (sort string<? (template-files template-dir))]
           [base (map (lambda (rel)
                        (if (string=? rel "chezstro.config.ss")
                            (let* ([text (read-file-string (path-join template-dir rel))]
                                   [new (set-config-title text title)])
                              (if new (list rel 'write new) (list rel 'copy (path-join template-dir rel))))
                            (list rel 'copy (path-join template-dir rel))))
                      files)]
           [extra (append
                    (if (member ".gitignore" files) '()
                        (list (list ".gitignore" 'write "dist/\n.chezstro-cache/\n.env\nnode_modules/\n")))   ; chezstro-pfu.5: .env, chezstro-2tg.1: node_modules
                    (if (member "README.md" files) '()
                        (list (list "README.md" 'write (readme-text title (alist-ref options 'template "basics")))))
                    (if (or (alist-ref options 'no-ai #f) (member "AGENTS.md" files)) '()
                        (list (list "AGENTS.md" 'write (agents-text title)))))])
      (append base extra)))

  (define (apply-plan! dest plan)
    (for-each (lambda (item)
                (let ([to (path-join dest (car item))])
                  (case (cadr item)
                    [(copy) (copy-file (caddr item) to)]
                    [(write) (write-file-string to (caddr item))])))
              plan))

  ;; Single-quote a string for /bin/sh.
  (define (shell-quote s)
    (string-append "'" (string-replace-all s "'" "'\\''") "'"))

  ;; chezstro-r4d.3
  ;; ------------------------------------------------------------ add
  ;; What `chezstro add <name>` knows. Each entry: name, description, and the
  ;; config changes as (key item-datum ...).
  (define known-additions
    '(("sitemap" "Write sitemap.xml (needs site in the config)"
       (integrations "sitemap"))
      ;; chezstro-ui2.10
      ("robots" "Write robots.txt, pointing at the sitemap"
       (integrations "robots"))
      ("analytics" "Analytics scripts in built pages (then set (analytics . ((plausible . \"your.domain\")))))"
       (integrations "analytics"))
      ("react" "React islands: (island (@ (framework \"react\") ...))"
       (import-map ("react" . "https://esm.sh/react@19")
                   ("react-dom/client" . "https://esm.sh/react-dom@19/client")
                   ("react/jsx-runtime" . "https://esm.sh/react@19/jsx-runtime")))   ; chezstro-ui2.2: JSX islands
      ("preact" "Preact islands"
       (import-map ("preact" . "https://esm.sh/preact@10")
                   ("preact/hooks" . "https://esm.sh/preact@10/hooks")
                   ("preact/jsx-runtime" . "https://esm.sh/preact@10/jsx-runtime")))   ; chezstro-ui2.2: JSX islands
      ("vue" "Vue islands"
       (import-map ("vue" . "https://esm.sh/vue@3")))
      ;; chezstro-ui2.5: .svelte and Solid islands, rendered on the server; svelte/
      ;; and solid-js/ cover every subpath their compilers import
      ("svelte" "Svelte 5 islands from .svelte files (npm install svelte esbuild)"
       (import-map ("svelte" . "https://esm.sh/svelte@5")
                   ("svelte/" . "https://esm.sh/svelte@5/")))
      ("solid" "Solid islands (npm install solid-js babel-preset-solid @babel/core@7 esbuild)"
       (import-map ("solid-js" . "https://esm.sh/solid-js@1")
                   ("solid-js/" . "https://esm.sh/solid-js@1/")))
      ;; chezstro-ui2.1: a stylesheet, not a config change
      ("tailwind" "Tailwind CSS in src/styles/global.css (processed with Node)"
       (file "src/styles/global.css" "@import \"tailwindcss\";\n"))))

  ;; chezstro-r4d.8: positions come from Chez's own reader (annotations), so
  ;; every lexical form (brackets, #; and nested #| |# comments, |sym|,
  ;; vectors, chars) is understood exactly as load-config reads it.
  (define (read-annotated text)
    (let* ([sfd (make-source-file-descriptor "chezstro.config.ss" (open-bytevector-input-port (string->utf8 text)))]
           [p (open-input-string text)])
      (let-values ([(ann pos) (get-datum/annotations p sfd 0)])
        (unless (eof-object? ann)   ; chezstro-r4d.9: comments only -> #f
          (let-values ([(more _) (get-datum/annotations p sfd pos)])
            (unless (eof-object? more)
              (error 'chezstro "chezstro.config.ss must hold one alist"))))
        (and (not (eof-object? ann)) ann))))

  (define (ann-start a) (source-object-bfp (annotation-source a)))
  (define (ann-end a) (source-object-efp (annotation-source a)))

  ;; Add items to the list under key in the config alist text, keeping
  ;; comments and layout. Items already present are skipped; for alist items
  ;; ("pkg" . url) presence means the same car. Returns (values new-text added).
  (define (config-add-items text key items)
    (let* ([ann (if (string-blank? text) #f (read-annotated text))]
           [config (if ann (annotation-stripped ann) '())]
           [_ (unless (and (list? config) (for-all pair? config))
                (error 'chezstro "chezstro.config.ss must hold one alist"))]
           [current (let ([e (assq key config)]) (if e (cdr e) '()))]
           [_ (unless (list? current) (error 'chezstro (format "~a in the config must be a list" key)))]
           [present? (lambda (item)
                       (if (pair? item)
                           (exists (lambda (c) (and (pair? c) (equal? (car c) (car item)))) current)
                           (member item current)))]
           [new (filter (lambda (i) (not (present? i))) items)]
           [indent (if (eq? key 'import-map) "\n               " " ")]
           [render (lambda (items sep) (string-join (map (lambda (i) (format "~s" i)) items) sep))]
           [splice (lambda (at str) (string-append (substring text 0 at) str (substring text at (string-length text))))])
      (define (result new-text)
        ;; the edit must leave every new item in the live value of key
        (let* ([c (guard (x [#t #f]) (annotation-stripped (read-annotated new-text)))]
               [v (and (list? c) (assq key c))])
          (unless (and v (list? (cdr v))
                       (for-all (lambda (i) (if (pair? i) (assoc (car i) (cdr v)) (member i (cdr v)))) new))
            (error 'chezstro "could not edit chezstro.config.ss safely; add it by hand"))
          (values new-text new)))
      (cond
        [(null? new) (values text '())]
        ;; chezstro-r4d.9: empty, or only comments: keep them, add the alist after
        [(not ann) (result (string-append text
                                          (if (or (string=? text "") (string-suffix? "\n" text)) "" "\n")
                                          (format "((~a . (~a)))\n" key (render new " "))))]
        [else
         (let* ([entries (annotation-expression ann)]
                [entry (find (lambda (e) (let ([d (annotation-stripped e)]) (and (pair? d) (eq? (car d) key)))) entries)])
           (if entry
               ;; (key a b) reads as a list of annotations; (key . (a b)) as a
               ;; pair whose cdr annotates the inner list (positions included)
               (let loop ([rest (cdr (annotation-expression entry))] [items '()] [inner #f])
                 (cond
                   [(annotation? rest)
                    (loop (annotation-expression rest) items rest)]
                   [(pair? rest) (loop (cdr rest) (cons (car rest) items) inner)]
                   [(pair? items)   ; after the last existing item
                    (result (splice (ann-end (car items)) (string-append indent (render new indent))))]
                   [inner           ; inside the empty inner list
                    (result (splice (+ (ann-start inner) 1) (render new indent)))]
                   [else            ; (key): before its closing paren
                    (result (splice (- (ann-end entry) 1) (string-append " " (render new indent))))]))
               ;; a new entry before the alist's closing paren
               (let ([close (- (ann-end ann) 1)])
                 (result (splice close (string-append (if (null? entries) "" "\n ")
                                                      (format "(~a . (~a))" key (render new indent))))))))])))

  ;; Add a known integration or a local integration file to the project's
  ;; config, writing the file. Returns (values description key added-items).
  (define (add-integration root name)
    (let* ([config-file (path-join root "chezstro.config.ss")]
           [text (let ([t (and (file-exists? config-file) (read-file-string config-file))])
                   (if (string? t) t ""))]   ; chezstro-r4d.9: an empty file reads as eof
           [known (assoc name known-additions)]
           [change (cond
                     [known (caddr known)]
                     [(and (string-suffix? ".ss" name) (file-exists? (path-join root name)))
                      (list 'integrations name)]
                     [(string-suffix? ".ss" name) (error 'chezstro (format "~a not found in ~a" name root))]
                     [else (error 'chezstro
                                  (format "don't know how to add ~s; try ~a, or a path like src/integrations/x.ss"
                                          name (string-join (map car known-additions) ", ")))])])
      (if (eq? (car change) 'file)
          ;; chezstro-ui2.1: write the file, or put the line first in one that
          ;; lacks it (after an @charset, which must stay first); key 'file
          ;; for a new file, 'file-edit for an existing one
          (let* ([f (path-join root (cadr change))] [line (caddr change)]
                 [old (let ([t (and (file-exists? f) (read-file-string f))]) (and (string? t) t))])
            (cond
              [(and old (tailwind-v4-import? old)) (values (cadr known) 'file '())]
              [old
               (let ([at (and (string-prefix? "@charset" old)
                              (let ([nl (string-contains old "\n")]) (if nl (+ nl 1) (string-length old))))])
                 (write-file-string f (if at
                                          (string-append (substring old 0 at) (if (string-suffix? "\n" (substring old 0 at)) "" "\n")
                                                         line (substring old at (string-length old)))
                                          (string-append line old)))
                 (values (cadr known) 'file-edit (list (cadr change))))]
              [else (write-file-string f line)
                    (values (cadr known) 'file (list (cadr change)))]))
      (let-values ([(new-text added) (config-add-items text (car change) (cdr change))])
        (unless (null? added)
          ;; make sure the edit still reads as one alist before writing
          (let ([p (open-input-string new-text)])
            (unless (and (list? (read p)) (eof-object? (read p)))
              (error 'chezstro "could not edit chezstro.config.ss safely; add it by hand")))
          (write-file-string config-file new-text))
        (values (if known (cadr known) "integration file") (car change) added))))))
