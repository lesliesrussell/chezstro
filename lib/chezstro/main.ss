;; chezstro-jvb
;; chezstro command line: new | build | dev | preview | routes
(import (chezscheme)
        (chezstro util) (chezstro build) (chezstro router) (chezstro server) (chezstro check))

(define version "0.1.0")

(define (usage)
  (display "chezstro — an Astro-style static site generator in Chez Scheme

Usage:
  chezstro new <dir>            scaffold a project (from examples/blog)
  chezstro build [dir]          build the site into dist/
  chezstro dev [dir] [opts]     serve with rebuild-on-save and live reload
  chezstro preview [dir] [opts] serve the built dist/ (and on-demand pages)
  chezstro serve [dir] [opts]   production server: same as preview
  chezstro routes [dir]         list the routes in src/pages
  chezstro check [dir]          build to a scratch dir and report broken
                                links, missing anchors and alt text

Options:
  --port <n>    port to listen on (default 4321)
  --host <ip>   address to bind (default 127.0.0.1; IPv6 too: ::1, ::)
"))

(define (die fmt . args)
  (let ([p (current-error-port)])
    (display "chezstro: " p)
    (display (apply format fmt args) p)
    (newline p)
    (exit 1)))

;; Split argv into positional args and an alist of --options.
(define (parse-args args)
  (let loop ([args args] [pos '()] [opts '()])
    (cond
      [(null? args) (values (reverse pos) opts)]
      [(string-prefix? "--" (car args))
       (let ([name (string->symbol (substring (car args) 2 (string-length (car args))))])
         (if (and (pair? (cdr args)) (not (string-prefix? "--" (cadr args))))
             (loop (cddr args) pos (cons (cons name (cadr args)) opts))
             (loop (cdr args) pos (cons (cons name #t) opts))))]
      [else (loop (cdr args) (cons (car args) pos) opts)])))

(define (project-dir pos)
  (let ([dir (if (pair? pos) (car pos) ".")])
    (unless (file-directory? dir) (die "~a is not a directory" dir))
    dir))

(define (port-opt opts)
  (let ([p (alist-ref opts 'port "4321")])
    (or (and (string? p) (string->number p)) (die "--port needs a number"))))

;; chezstro-r4d.1
(define (plural n word) (format "~a ~a~a" n word (if (= n 1) "" "s")))

(define (run-build dir)
  (let ([r (build-site dir)])
    (for-each (lambda (p) (printf "  ~a  →  ~a\n" (car p) (cdr p))) (build-result-pages r))
    ;; chezstro-px0
    (for-each (lambda (rt) (printf "  λ src/pages/~a  (on demand)\n" (route-file rt))) (build-result-on-demand r))
    (printf "\n  ✓ ~a built into ~a in ~ams\n"  ; chezstro-r4d.1
            (plural (length (build-result-pages r)) "page") (build-result-out-dir r) (build-result-millis r))))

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

(define (run-new pos)
  (when (null? pos) (die "usage: chezstro new <dir>"))
  (let* ([dest (car pos)]
         [home (or (getenv "CHEZSTRO_HOME") (die "CHEZSTRO_HOME is not set; run via bin/chezstro"))]
         [template (path-join home "examples" "blog")])
    (when (and (file-exists? dest) (pair? (directory-list dest)))
      (die "~a exists and is not empty" dest))
    (for-each (lambda (rel)
                ;; chezstro-7n4: keep .gitignore, skip build output and caches
                (unless (or (string-prefix? "dist/" rel) (string-prefix? ".chezstro-cache/" rel)
                            (and (string-prefix? "." (path-last rel)) (not (string=? (path-last rel) ".gitignore"))))
                  (copy-file (path-join template rel) (path-join dest rel))))
              (directory-walk template))
    (printf "\n  ✓ created ~a\n\n  next:\n    cd ~a\n    chezstro dev\n\n" dest dest)))

(define (main args)
  (let-values ([(pos opts) (parse-args args)])
    (let ([cmd (if (pair? pos) (car pos) "help")] [rest (if (pair? pos) (cdr pos) '())])
      (guard (c [#t (die "~a" (condition->string c))])
        (cond
          [(or (alist-ref opts 'version) (string=? cmd "version")) (printf "chezstro ~a\n" version)]
          [(or (alist-ref opts 'help) (member cmd '("help" "-h"))) (usage)]
          [(string=? cmd "build") (run-build (project-dir rest))]
          [(string=? cmd "dev")
           (serve-dev (project-dir rest) (alist-ref opts 'host "127.0.0.1") (port-opt opts))]
          [(member cmd '("preview" "serve"))   ; chezstro-px0
           (serve-preview (project-dir rest) (alist-ref opts 'host "127.0.0.1") (port-opt opts))]
          [(string=? cmd "routes") (run-routes (project-dir rest))]
          [(string=? cmd "check") (run-check (project-dir rest))]
          [(string=? cmd "new") (run-new rest)]
          [else (usage) (exit 1)])))))

(main (cdr (command-line)))
