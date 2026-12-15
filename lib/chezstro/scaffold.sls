#!chezscheme
;; chezstro-r4d.2
;; Project scaffolding for `chezstro new`: template lookup (built-in names,
;; local paths, git repositories), the file plan, and personalisation
;; (title, README.md, AGENTS.md, .gitignore).
(library (chezstro scaffold)
  (export builtin-templates builtin-template-dir parse-git-spec
          title-from-dir set-config-title readme-text agents-text
          plan-project apply-plan! template-files shell-quote
          known-additions config-add-items add-integration)  ; chezstro-r4d.3
  (import (chezscheme) (chezstro util))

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
            (directory-walk dir)))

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
                        (list (list ".gitignore" 'write "dist/\n.chezstro-cache/\n")))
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
      ("react" "React islands: (island (@ (framework \"react\") ...))"
       (import-map ("react" . "https://esm.sh/react@19")
                   ("react-dom/client" . "https://esm.sh/react-dom@19/client")))
      ("preact" "Preact islands"
       (import-map ("preact" . "https://esm.sh/preact@10")
                   ("preact/hooks" . "https://esm.sh/preact@10/hooks")))
      ("vue" "Vue islands"
       (import-map ("vue" . "https://esm.sh/vue@3")))
      ("svelte" "Svelte 5 islands (compile components to JS first)"
       (import-map ("svelte" . "https://esm.sh/svelte@5")
                   ("svelte/internal/client" . "https://esm.sh/svelte@5/internal/client")
                   ("svelte/internal/disclose-version" . "https://esm.sh/svelte@5/internal/disclose-version")))
      ("solid" "Solid islands"
       (import-map ("solid-js" . "https://esm.sh/solid-js@1")
                   ("solid-js/web" . "https://esm.sh/solid-js@1/web")))))

  ;; Positions in config text. The scanner skips strings, characters and
  ;; comments so parentheses inside them don't count.
  (define (skip-atmosphere text i)
    (let ([n (string-length text)])
      (let loop ([i i])
        (cond
          [(>= i n) i]
          [(char-whitespace? (string-ref text i)) (loop (+ i 1))]
          [(char=? (string-ref text i) #\;)
           (let eol ([j i]) (if (or (>= j n) (char=? (string-ref text j) #\newline)) (loop j) (eol (+ j 1))))]
          [(and (< (+ i 1) n) (char=? (string-ref text i) #\#) (char=? (string-ref text (+ i 1)) #\|))
           (let ([e (string-contains text "|#" (+ i 2))]) (loop (if e (+ e 2) n)))]
          [else i]))))

  ;; End (exclusive) of the datum starting at i.
  (define (datum-end text i)
    (let ([n (string-length text)])
      (define (atom-end j)
        (if (or (>= j n) (memv (string-ref text j) '(#\( #\) #\space #\tab #\newline #\return #\; #\")))
            j
            (atom-end (+ j 1))))
      (cond
        [(>= i n) (error 'chezstro "config ends too early")]
        [(char=? (string-ref text i) #\")
         (let loop ([j (+ i 1)])
           (cond [(>= j n) (error 'chezstro "unterminated string in config")]
                 [(char=? (string-ref text j) #\\) (loop (+ j 2))]
                 [(char=? (string-ref text j) #\") (+ j 1)]
                 [else (loop (+ j 1))]))]
        [(and (< (+ i 1) n) (char=? (string-ref text i) #\#) (char=? (string-ref text (+ i 1)) #\\))
         (atom-end (+ i 3))]
        [(memv (string-ref text i) '(#\' #\` #\,)) (datum-end text (skip-atmosphere text (+ i 1)))]
        [(char=? (string-ref text i) #\()
         (let loop ([j (skip-atmosphere text (+ i 1))])
           (cond [(>= j n) (error 'chezstro "unbalanced parentheses in config")]
                 [(char=? (string-ref text j) #\)) (+ j 1)]
                 [else (loop (skip-atmosphere text (datum-end text j)))]))]
        [else (atom-end i)])))

  ;; Add items to the list under key in the config alist text, keeping
  ;; comments and layout. Items already present are skipped; for alist items
  ;; ("pkg" . url) presence means the same car. Returns (values new-text added).
  (define (config-add-items text key items)
    (let* ([config (if (string-blank? text) '() (read (open-input-string text)))]
           [_ (unless (list? config) (error 'chezstro "chezstro.config.ss must hold one alist"))]
           [current (let ([e (assq key config)]) (if e (cdr e) '()))]
           [_ (unless (list? current) (error 'chezstro (format "~a in the config must be a list" key)))]
           [present? (lambda (item)
                       (if (pair? item)
                           (exists (lambda (c) (and (pair? c) (equal? (car c) (car item)))) current)
                           (member item current)))]
           [new (filter (lambda (i) (not (present? i))) items)]
           [render (lambda (items) (string-join (map (lambda (i) (format "~s" i)) items) " "))])
      (cond
        [(null? new) (values text '())]
        [(string-blank? text)
         (values (format "((~a . (~a)))\n" key (render new)) new)]
        [(assq key config)
         ;; find the entry at depth 1 and the list holding its items
         (let* ([open (skip-atmosphere text 0)]
                [entry (let loop ([j (skip-atmosphere text (+ open 1))])
                         (let ([end (datum-end text j)])
                           (if (and (char=? (string-ref text j) #\()
                                    (let ([k (skip-atmosphere text (+ j 1))])
                                      (string=? (substring text k (datum-end text k)) (symbol->string key))))
                               j
                               (loop (skip-atmosphere text end)))))]
                [after-key (skip-atmosphere text (datum-end text (skip-atmosphere text (+ entry 1))))]
                [insert-at
                 (if (and (char=? (string-ref text after-key) #\.)
                          (char=? (string-ref text (skip-atmosphere text (+ after-key 1))) #\())
                     (- (datum-end text (skip-atmosphere text (+ after-key 1))) 1)
                     (- (datum-end text entry) 1))]
                [indent (if (eq? key 'import-map) "\n               " " ")]
                [sep (if (char=? (string-ref text (- insert-at 1)) #\() "" indent)])
           (values (string-append (substring text 0 insert-at) sep
                                  (string-join (map (lambda (i) (format "~s" i)) new) indent)
                                  (substring text insert-at (string-length text)))
                   new))]
        [else
         ;; new entry before the alist's closing paren
         (let* ([open (skip-atmosphere text 0)]
                [close (- (datum-end text open) 1)]
                [empty? (= (skip-atmosphere text (+ open 1)) close)])
           (values (string-append (substring text 0 close)
                                  (if empty? "" "\n ")
                                  (format "(~a . (~a))" key
                                          (if (eq? key 'import-map)
                                              (string-join (map (lambda (i) (format "~s" i)) new) "\n               ")
                                              (render new)))
                                  (substring text close (string-length text)))
                   new))])))

  ;; Add a known integration or a local integration file to the project's
  ;; config, writing the file. Returns (values description key added-items).
  (define (add-integration root name)
    (let* ([config-file (path-join root "chezstro.config.ss")]
           [text (if (file-exists? config-file) (read-file-string config-file) "")]
           [known (assoc name known-additions)]
           [change (cond
                     [known (caddr known)]
                     [(and (string-suffix? ".ss" name) (file-exists? (path-join root name)))
                      (list 'integrations name)]
                     [(string-suffix? ".ss" name) (error 'chezstro (format "~a not found in ~a" name root))]
                     [else (error 'chezstro
                                  (format "don't know how to add ~s; try ~a, or a path like src/integrations/x.ss"
                                          name (string-join (map car known-additions) ", ")))])])
      (let-values ([(new-text added) (config-add-items text (car change) (cdr change))])
        (unless (null? added)
          ;; make sure the edit still reads as one alist before writing
          (let ([p (open-input-string new-text)])
            (unless (and (list? (read p)) (eof-object? (read p)))
              (error 'chezstro "could not edit chezstro.config.ss safely; add it by hand")))
          (write-file-string config-file new-text))
        (values (if known (cadr known) "integration file") (car change) added)))))
