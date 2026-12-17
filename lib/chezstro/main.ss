;; chezstro-jvb
;; chezstro command line: new | build | dev | preview | routes
(import (chezscheme)
        (chezstro util) (chezstro build) (chezstro router) (chezstro server) (chezstro check)
        (chezstro scaffold)  ; chezstro-r4d.2
        (only (chezstro scheme-islands) chez-wasm-describe))  ; chezstro-88b.1

(define version "0.1.0")

(define (usage)
  (display "chezstro — an Astro-style static site generator in Chez Scheme

Usage:
  chezstro new [dir] [opts]     create a project (asks questions in a terminal)
  chezstro build [dir]          build the site into dist/
  chezstro dev [dir] [opts]     serve with rebuild-on-save and live reload
  chezstro preview [dir] [opts] serve the built dist/ (and on-demand pages)
  chezstro serve [dir] [opts]   production server: same as preview
  chezstro add <name>... [dir]  set up sitemap, robots, analytics, react,
                                preact, vue, svelte, solid, tailwind, or a
                                src/integrations/*.ss file
  chezstro routes [dir]         list the routes in src/pages
  chezstro info [dir]           versions, install location and project settings
  chezstro check [dir]          build to a scratch dir and report broken
                                links, missing anchors and alt text

Options for new:
  --template <t>  basics (default), blog, docs, minimal, ssr; a directory;
                  or a git repo: user/repo[/sub/dir][#ref], github:, gitlab:,
                  bitbucket:, or an https://, ssh://, git@ or file:// URL
  --title <s>     site title (default: from the directory name)
  --git, --no-git initialise a git repository with a first commit
  -y, --yes       accept every default without asking
  --dry-run       list the files that would be created
  --no-ai         don't write AGENTS.md
  --add <name>    run chezstro add afterwards (repeatable)

Options for dev, preview and serve:
  --open        (dev) open the browser once the server is up
  --no-hotkeys  (dev) don't read o/r/q commands from the terminal
  --port <n>    port to listen on (default $PORT, else 4321)
  --host <ip>   address to bind (default $HOST, else 127.0.0.1;
                IPv6 too: ::1, ::)
"))

(define (die fmt . args)
  (let ([p (current-error-port)])
    (display "chezstro: " p)
    (display (apply format fmt args) p)
    (newline p)
    (exit 1)))

;; Split argv into positional args and an alist of --options.
;; chezstro-r4d.2: flags in boolean-flags never take a value; --name=value
;; works; -y is --yes; repeated options (--add a --add b) all appear in the
;; alist, newest first.
(define boolean-flags '(yes no-git git dry-run no-ai help version open no-hotkeys))  ; chezstro-r4d.8

(define (parse-args args)
  (let loop ([args args] [pos '()] [opts '()])
    (cond
      ;; chezstro-r4d.8: opts stay newest first, so the last --port wins
      [(null? args) (values (reverse pos) opts)]
      [(member (car args) '("-y")) (loop (cdr args) pos (cons '(yes . #t) opts))]
      [(member (car args) '("-h")) (loop (cdr args) pos (cons '(help . #t) opts))]
      [(string-prefix? "--" (car args))
       (let* ([arg (substring (car args) 2 (string-length (car args)))]
              [eq (string-index arg #\=)])
         (if eq
             (loop (cdr args) pos (cons (cons (string->symbol (substring arg 0 eq)) (substring arg (+ eq 1) (string-length arg))) opts))
             (let ([name (string->symbol arg)])
               (if (and (not (memq name boolean-flags)) (pair? (cdr args)) (not (string-prefix? "--" (cadr args))))
                   (loop (cddr args) pos (cons (cons name (cadr args)) opts))
                   (loop (cdr args) pos (cons (cons name #t) opts))))))]
      [else (loop (cdr args) (cons (car args) pos) opts)])))

(define (project-dir pos)
  (let ([dir (if (pair? pos) (car pos) ".")])
    (unless (file-directory? dir) (die "~a is not a directory" dir))
    dir))

;; chezstro-r4d.4: --port, else $PORT, else 4321
(define (port-opt opts)
  (let* ([env (getenv "PORT")]
         [p (alist-ref opts 'port (if (and env (not (string=? env ""))) env "4321"))])
    (let ([n (and (string? p) (string->number p))])
      (or (and n (exact? n) (integer? n) (<= 0 n 65535) n)
          (die "~a needs a port number, not ~s" (if (alist-ref opts 'port) "--port" "PORT") p)))))

;; chezstro-r4d.4: --host, else $HOST, else 127.0.0.1. Some shells export
;; HOST as the machine name, so $HOST counts only when it is an IP address
;; (ip-literal? is shared with the standalone server).

(define (host-opt opts)
  (let ([h (alist-ref opts 'host #f)] [env (getenv "HOST")])
    (cond [(equal? h "localhost") "127.0.0.1"]
          [(string? h) h]
          [h (die "--host needs an address")]
          [(and env (ip-literal? env)) env]
          [(equal? env "localhost") "127.0.0.1"]   ; chezstro-r4d.8
          [else
           (when (and env (not (string=? env "")))
             (printf "  (ignoring HOST=~a: not an IP address)\n" env))
           "127.0.0.1"])))

;; chezstro-r4d.1
(define (plural n word) (format "~a ~a~a" n word (if (= n 1) "" "s")))

(define (run-build dir)
  (let ([r (build-site dir)])
    (for-each (lambda (p) (printf "  ~a  →  ~a\n" (car p) (cdr p))) (build-result-pages r))
    ;; chezstro-px0
    (for-each (lambda (rt) (printf "  λ src/pages/~a  (on demand)\n" (route-file rt))) (build-result-on-demand r))
    (printf "\n  ✓ ~a built into ~a in ~ams\n"  ; chezstro-r4d.1
            (plural (length (build-result-pages r)) "page") (build-result-out-dir r) (build-result-millis r))
    ;; chezstro-r4d.8
    (when (file-directory? (path-join (build-result-out-dir r) "_server"))
      (printf "  ✓ standalone server in ~a: run sh ~a\n    (it holds your sources and any server islands key: deploy it as a server, not to a static file host)\n"
              (path-join (build-result-out-dir r) "_server") (path-join (build-result-out-dir r) "_server" "run")))))

;; chezstro-s5o
(define (run-check dir)
  (let-values ([(problems pages) (check-site dir)])
    (if (null? problems)
        (printf "\n  ✓ ~a checked, no problems\n" (plural pages "page"))
        (let loop ([ps problems] [last #f])
          (if (null? ps)
              (begin (printf "\n  ✗ ~a in ~a\n" (plural (length problems) "problem") (plural pages "page"))
                     (exit 1))
              (let ([f (problem-file (car ps))])
                (unless (equal? f last) (printf "\n  ~a\n" f))
                (printf "    - ~a\n" (problem-message (car ps)))
                (loop (cdr ps) f)))))))

(define (run-routes dir)
  (let ([routes (discover-routes (path-join dir "src" "pages"))])
    (for-each (lambda (r)
                (printf "  ~a~a  ~a~a\n"
                        (if (null? (route-segments r)) "/" (string-append "/" (string-join (route-segments r) "/")))
                        (if (memq (route-kind r) '(endpoint)) "" (if (null? (route-segments r)) "" "/"))
                        (route-file r)
                        (if (route-dynamic? r) "  (dynamic)" "")))
              routes)))

;; chezstro-r4d.2
;; ---------------------------------------------------------------- new
(define (tty?) (zero? (system "test -t 0 && test -t 1")))
(define (have-git?) (zero? (system "command -v git >/dev/null 2>&1")))
(define (inside-git-work-tree? dir)
  (zero? (system (format "git -C ~a rev-parse --is-inside-work-tree >/dev/null 2>&1" (shell-quote dir)))))

(define (ask question default)
  (printf "  ~a ~a " question (if (string=? default "") "›" (format "(~a) ›" default)))
  (flush-output-port (current-output-port))
  (let ([line (get-line (current-input-port))])
    (if (eof-object? line)
        (begin (newline) default)
        (let ([t (string-trim line)]) (if (string=? t "") default t)))))

(define (ask-yes question default)
  (let ([a (string-downcase (ask question (if default "Y/n" "y/N")))])
    (cond [(member a '("y" "yes")) #t] [(member a '("n" "no")) #f] [else default])))

(define (ask-template)
  (printf "\n  Which template?\n")
  (let loop ([ts builtin-templates] [i 1])
    (unless (null? ts)
      (printf "    ~a. ~8a ~a\n" i (car (car ts)) (caddr (car ts)))
      (loop (cdr ts) (+ i 1))))
  (let* ([a (ask "Number, name, path or user/repo" "basics")]
         [n (string->number a)])
    (if (and n (integer? n) (<= 1 n (length builtin-templates)))
        (car (list-ref builtin-templates (- n 1)))
        a)))

(define (parent-dir p)
  (let ([segs (filter (lambda (s) (not (string=? s ""))) (string-split p #\/))])
    (cond [(<= (length segs) 1) (if (string-prefix? "/" p) "/" ".")]
          [else (string-append (if (string-prefix? "/" p) "/" "")
                               (string-join (reverse (cdr (reverse segs))) "/"))])))

;; Resolve a template name to a directory, calling k with it. Git templates
;; are cloned into a temporary directory that is removed afterwards.
;; chezstro-r4d.8: errors here raise (never exit) so a fetched clone is
;; always removed; the clone lives in a fresh mktemp -d directory.
(define (make-temp-dir)
  (let* ([p (process "mktemp -d \"${TMPDIR:-/tmp}/chezstro-template.XXXXXXXX\"")]
         [line (get-line (car p))])
    (close-port (car p)) (close-port (cadr p))
    (unless (and (string? line) (file-directory? line)) (error 'chezstro "could not create a temporary directory"))
    line))

(define (with-template home spec k)
  (define (check dir what)
    (unless (file-directory? dir) (error 'chezstro (format "template ~a not found" what)))
    (unless (file-directory? (path-join dir "src/pages"))
      (error 'chezstro (format "~a doesn't look like a chezstro project (no src/pages/)" what)))
    (let ([links (template-symlinks dir)])
      (unless (null? links)
        (printf "  skipping ~a in the template: ~a\n" (plural (length links) "symbolic link") (string-join links ", "))))
    dir)
  (define (first-segment s) (car (string-split s #\/)))
  (cond
    [(builtin-template-dir home spec) => (lambda (dir) (k (check dir spec)))]
    [(file-directory? spec) (k (check spec spec))]
    ;; a/b where a/ exists here is a mistyped local path, not a GitHub repo
    [(and (string-index spec #\/) (not (string-index spec #\:)) (file-directory? (first-segment spec)))
     (error 'chezstro (format "template ~a not found (no such directory)" spec))]
    [(parse-git-spec spec)
     => (lambda (g)
          (unless (have-git?) (error 'chezstro (format "git is needed to fetch ~a" spec)))
          (let* ([tmp (make-temp-dir)] [repo (path-join tmp "repo")])
            (guard (c [#t (remove-tree tmp) (raise c)])
              (printf "  fetching ~a~a ...\n" (car g) (if (cadr g) (string-append " #" (cadr g)) ""))
              (unless (zero? (system (format "git clone --quiet --depth 1 ~a -- ~a ~a"
                                             (if (cadr g) (string-append "--branch " (shell-quote (cadr g))) "")
                                             (shell-quote (car g)) (shell-quote repo))))
                (error 'chezstro (format "could not clone ~a" (car g))))
              (let ([dir (if (caddr g) (path-join repo (caddr g)) repo)])
                ;; the sub directory must be real directories all the way down
                (when (caddr g)
                  (let loop ([segs (string-split (caddr g) #\/)] [at repo])
                    (unless (null? segs)
                      (let ([next (path-join at (car segs))])
                        (when (file-symbolic-link? next)
                          (error 'chezstro (format "~a is a symbolic link in the template repository" (caddr g))))
                        (loop (cdr segs) next)))))
                (let ([r (k (check dir spec))])
                  (remove-tree tmp)
                  r)))))]
    [else
     (error 'chezstro (format "unknown template ~s; try one of: ~a, a directory, or user/repo"
                              spec (string-join (map car builtin-templates) ", ")))]))

(define (run-new pos opts)
  (let* ([home (or (getenv "CHEZSTRO_HOME") (die "CHEZSTRO_HOME is not set; run via bin/chezstro"))]
         [interactive? (and (not (alist-ref opts 'yes)) (not (alist-ref opts 'dry-run)) (tty?))]
         [_ (when interactive? (printf "\n  (λ) chezstro new\n\n"))]
         [dest (cond [(pair? pos) (car pos)]
                     [interactive? (ask "Where should the project go?" "./my-site")]
                     [else (die "usage: chezstro new <dir> [--template name] (see chezstro help)")])]
         [_ (when (and (file-exists? dest) (not (file-directory? dest))) (die "~a is a file" dest))]
         [_ (when (and (file-directory? dest) (pair? (directory-list dest))) (die "~a exists and is not empty" dest))]
         [template (let ([t (alist-ref opts 'template)])
                     (cond [(string? t) t]
                           [t (die "--template needs a name")]
                           [interactive? (ask-template)]
                           [else "basics"]))]
         [title (let ([t (alist-ref opts 'title)]) (if (string? t) t (title-from-dir dest)))]
         ;; chezstro-r4d.3: --add may repeat; names are checked before anything is written
         [adds (map (lambda (o) (if (string? (cdr o)) (cdr o) (die "--add needs a name")))
                    (reverse (filter (lambda (o) (eq? (car o) 'add)) opts)))]   ; chezstro-r4d.8: in order
         [_ (for-each (lambda (a) (unless (or (assoc a known-additions) (string-suffix? ".ss" a))
                                    (die "--add: don't know ~s; try ~a" a (string-join (map car known-additions) ", "))))
                      adds)]
         [git? (cond [(alist-ref opts 'no-git) #f]
                     [(alist-ref opts 'git) (or (have-git?) (die "--git: git is not installed"))]
                     [(not (have-git?)) #f]
                     [(inside-git-work-tree? (parent-dir dest))
                      (when interactive? (printf "  (already inside a git repository: not running git init)\n"))
                      #f]
                     [interactive? (ask-yes "Initialise a git repository?" #t)]
                     [else (and (alist-ref opts 'yes) #t)])])
    (with-template home template
      (lambda (dir)
        ;; chezstro-r4d.8: local integration files must be in the template
        (for-each (lambda (a)
                    (when (and (not (assoc a known-additions)) (not (file-regular? (path-join dir a))))
                      (error 'chezstro (format "--add ~a: no such file in the template" a))))
                  adds)
        (let ([plan (plan-project dir `((title . ,title) (template . ,template) (no-ai . ,(alist-ref opts 'no-ai #f))))])
          (if (alist-ref opts 'dry-run)
              (begin
                (printf "\n  would create ~a from ~a (~a):\n" dest template (plural (length plan) "file"))
                (for-each (lambda (item) (printf "    ~a~a\n" (car item) (if (eq? (cadr item) 'write) "  (generated)" ""))) plan)
                (for-each (lambda (a) (printf "  would add ~a\n" a)) adds)  ; chezstro-r4d.3
                (when git? (printf "  would run git init and commit\n"))
                (newline))
              (begin
                ;; chezstro-r4d.8: a failure part way removes what was written
                (let ([existed? (file-directory? dest)])
                  (guard (c [#t (if existed?
                                    (for-each (lambda (n) (remove-tree (path-join dest n))) (directory-list dest))
                                    (remove-tree dest))
                                (printf "  ✗ setup failed, so ~a was removed again\n" dest)   ; chezstro-r4d.9
                                (raise c)])
                    (apply-plan! dest plan)
                    (printf "\n  ✓ created ~a from the ~a template (~a)\n" dest template (plural (length plan) "file"))
                    (report-additions dest adds)))  ; chezstro-r4d.3
                (when git?
                  (if (zero? (system (format "cd ~a && git init -q && git add -A && git commit -q -m ~a >/dev/null 2>&1"
                                             (shell-quote dest) (shell-quote "Initial commit from chezstro"))))
                      (printf "  ✓ initialised a git repository\n")
                      (printf "  ! git init or the first commit failed; run git yourself in ~a\n" dest)))
                (printf "\n  next:\n    cd ~a\n    chezstro dev        # http://127.0.0.1:4321/\n\n" (shell-arg dest))
                (printf "  then open src/pages/ and start editing.\n\n"))))))))

;; chezstro-r4d.3
;; ---------------------------------------------------------------- add
(define (project-root? d)
  (and (file-directory? d)
       (or (file-exists? (path-join d "chezstro.config.ss")) (file-directory? (path-join d "src/pages")))))

(define (report-additions root names)
  (for-each
    (lambda (name)
      (let-values ([(what key added) (add-integration root name)])
        (cond
          [(null? added) (printf "  · ~a is already set up\n" name)]
          ;; chezstro-ui2.1
          [(eq? key 'file) (printf "  ✓ ~a: wrote ~a\n" name (string-join added ", "))]
          [(eq? key 'file-edit) (printf "  ✓ ~a: added its @import to ~a\n" name (string-join added ", "))]
          [else
           (printf "  ✓ ~a: added ~a to ~a\n" name
                   (string-join (map (lambda (a) (format "~s" (if (pair? a) (car a) a))) added) ", ") key)])
        ;; chezstro-ui2.1
        (when (string=? name "tailwind")
          (printf "    link it in your layout's head: (Stylesheet (@ (src \"global.css\")))\n")
          (printf "    it's processed with Node, as in Astro: npm install tailwindcss @tailwindcss/postcss\n"))
        (when (and (string=? name "sitemap")
                   (not (alist-ref (read-config-file root) 'site #f)))
          (printf "    note: set (site . \"https://your.domain\") in chezstro.config.ss, or no sitemap is written\n"))
        (when (and (pair? added) (assoc name '(("react") ("preact") ("vue") ("svelte") ("solid"))))
          (printf "    use it: (island (@ (component \"Name\") (framework ~s) (client \"visible\")))\n" name)
          ;; chezstro-ui2.5: Svelte and Solid compile in Node too
          (printf "    with src/islands/~a default-exporting the component\n"
                  (cdr (assoc name '(("react" . "Name.jsx (or .js)") ("preact" . "Name.jsx (or .js)") ("vue" . "Name.js")
                                     ("svelte" . "Name.svelte") ("solid" . "Name.jsx or .tsx, importing solid-js")))))
          ;; chezstro-2tg.1: the server render runs in Node with the project's packages
          (let ([pkgs (assoc name '(("react" . "react react-dom") ("preact" . "preact preact-render-to-string") ("vue" . "vue")
                                    ("svelte" . "svelte esbuild") ("solid" . "solid-js babel-preset-solid @babel/core@7 esbuild")))])
            (printf "    it renders on the server, as in Astro: npm install ~a (Node.js needed)\n" (cdr pkgs))
            (when (member name '("svelte" "solid"))
              (printf "    keep the import map's version (esm.sh/~a@N) the one in node_modules\n" (if (string=? name "solid") "solid-js" name)))))))
    names))

(define (read-config-file root)
  (let ([f (path-join root "chezstro.config.ss")])
    (if (file-exists? f)
        (let ([d (read (open-input-string (read-file-string f)))]) (if (list? d) d '()))
        '())))

(define (run-add pos)
  (let* ([last-dir? (and (>= (length pos) 2)
                         (not (assoc (car (last-pair pos)) known-additions))
                         (project-root? (car (last-pair pos))))]
         [root (if last-dir? (car (last-pair pos)) ".")]
         [names (if last-dir? (reverse (cdr (reverse pos))) pos)])
    (when (null? names)
      (printf "usage: chezstro add <name>... [dir]\n\n")
      (for-each (lambda (k) (printf "  ~10a ~a\n" (car k) (cadr k))) known-additions)
      (printf "  ~10a ~a\n\n" "<file>.ss" "a local integration, e.g. src/integrations/links.ss")
      (exit 1))
    (unless (project-root? root) (die "~a is not a chezstro project (no chezstro.config.ss or src/pages/)" root))
    (report-additions root names)))

;; chezstro-r4d.7
;; ---------------------------------------------------------------- info
(define (run-info dir)
  (let* ([home (or (getenv "CHEZSTRO_HOME") "?")]
         [chez (let* ([v (scheme-version)] [p "Chez Scheme Version "])
                 (if (string-prefix? p v) (substring v (string-length p) (string-length v)) v))]
         [config (guard (c [#t (die "can't read ~a: ~a" (path-join dir "chezstro.config.ss")   ; chezstro-r4d.8
                                    (car (string-split (condition->string c) #\newline)))])
                   (load-config dir))]
         [show (lambda (label value) (printf "  ~13a ~a\n" label value))]
         [none (lambda (v) (if (or (not v) (null? v)) "none" v))]
         [list-of (lambda (xs) (if (null? xs) "none" (string-join (map (lambda (x) (format "~a" x)) xs) ", ")))])
    (printf "\n")
    (show "chezstro" version)
    (show "Chez Scheme" (format "~a (~a)" chez (machine-type)))
    (show "installed at" home)
    (show "chez-wasm" (chez-wasm-describe))   ; chezstro-88b.1: Scheme islands' browser runtime
    (show "reference" (path-join home "README.md"))
    (printf "\n")
    (show "project" dir)
    (show "title" (none (alist-ref config 'title #f)))
    (show "site" (none (alist-ref config 'site #f)))
    (show "base" (alist-ref config 'base "/"))
    (show "output" (alist-ref config 'output 'static))
    (show "adapter" (none (alist-ref config 'adapter #f)))
    (show "deploy" (let ([d (alist-ref config 'deploy #f)]) (if (list? d) (list-of d) (none d))))
    (show "integrations" (list-of (alist-ref config 'integrations '())))
    (show "import map" (list-of (map car (alist-ref config 'import-map '()))))
    (show "locales" (let ([i (alist-ref config 'i18n #f)]) (if i (list-of (alist-ref i 'locales '())) "none")))
    (guard (c [#t (show "routes" (format "(the project did not load: ~a)" (car (string-split (condition->string c) #\newline))))])
      (let ([routes (discover-routes (path-join dir "src" "pages"))]
            [project (open-project dir #f)])
        (show "routes" (format "~a (~a on demand)" (length routes) (length (project-on-demand project))))))
    (printf "\n")))

;; Quote a path for display in a shell command only when it needs it.
(define (shell-arg s)
  (if (for-all (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\- #\_ #\. #\/)))) (string->list s))
      s
      (shell-quote s)))

(define (main args)
  (let-values ([(pos opts) (parse-args args)])
    (let ([cmd (if (pair? pos) (car pos) "help")] [rest (if (pair? pos) (cdr pos) '())])
      ;; chezstro-r4d.9: "chezstro: Exception in chezstro: x" -> "chezstro: x"
      (guard (c [#t (die "~a" (let ([m (condition->string c)] [p "Exception in chezstro: "])
                                (if (string-prefix? p m) (substring m (string-length p) (string-length m)) m)))])
        (cond
          [(or (alist-ref opts 'version) (string=? cmd "version")) (printf "chezstro ~a\n" version)]
          [(or (alist-ref opts 'help) (member cmd '("help" "-h"))) (usage)]
          [(string=? cmd "build") (run-build (project-dir rest))]
          [(string=? cmd "dev")   ; chezstro-r4d.7: --open, and hotkeys in a terminal
           (serve-dev (project-dir rest) (host-opt opts) (port-opt opts)
                      (cons 'open (and (alist-ref opts 'open) #t))
                      ;; chezstro-e11: whenever stdin and stdout are this process's
                      ;; terminal; the reader waits while the job is in the background
                      (cons 'hotkeys (and (not (alist-ref opts 'no-hotkeys)) (tty?) (controlling-terminal?))))]
          [(string=? cmd "info") (run-info (project-dir rest))]  ; chezstro-r4d.7
          [(member cmd '("preview" "serve"))   ; chezstro-px0
           (serve-preview (project-dir rest) (host-opt opts) (port-opt opts) cmd)]
          [(string=? cmd "routes") (run-routes (project-dir rest))]
          [(string=? cmd "check") (run-check (project-dir rest))]
          [(string=? cmd "new") (run-new rest opts)]
          [(string=? cmd "add") (run-add rest)]  ; chezstro-r4d.3
          [else (usage) (exit 1)])))))

(main (cdr (command-line)))
