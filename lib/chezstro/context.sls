#!chezscheme
;; chezstro-jvb
;; Build-wide state, shared by the builder and the page-facing API.
(library (chezstro context)
  (export current-root current-config current-dev? current-page current-out-dir current-route
          config-ref src-path page-islands note-island!
          next-island-prefix! island-prefix-base   ; chezstro-ui2.14
          minify-output?   ; chezstro-ui2.3
          page-styles make-style-collector note-style! collected-styles
          make-page-info page-info? page-info-file page-info-url page-info-params page-info-props
          current-locals make-locals local-ref local-set! locals)   ; chezstro-pfu.1
  (import (chezscheme) (chezstro util))

  ;; Absolute (or cwd-relative) project directory being built.
  (define current-root (make-thread-parameter "."))   ; chezstro-pfu.7.1: per thread
  ;; Alist read from chezstro.config.ss merged over defaults.
  (define current-config (make-thread-parameter '()))   ; chezstro-pfu.7.1: per thread
  ;; chezstro-6a7: while get-static-paths runs, (route-file . params->url).
  (define current-route (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread

  ;; chezstro-7n4: output directory of the running build (#f outside builds).
  (define current-out-dir (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread
  ;; #t while serving with `chezstro dev`.
  (define current-dev? (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread

  (define-record-type page-info
    (fields file url params props))

  ;; The page currently being rendered (a page-info), or #f.
  (define current-page (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread

  ;; Names of islands rendered on the current page (hashtable used as a set).
  (define page-islands (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread

  (define (note-island! name)
    (let ([t (page-islands)])
      (when t (hashtable-set! t name #t))))

  ;; chezstro-ui2.14
  ;; A prefix for a React island's useId ids, unique on its page: r0-, r1-
  ;; (a server island's render counts from its own base). #f outside a page.
  ;; #f: r and a hash of the page's URL, so an island the router carries to
  ;; another page keeps ids that page doesn't use
  (define island-prefix-base (make-thread-parameter #f))
  (define island-counts (make-weak-eq-hashtable))
  (define island-counts-lock (make-mutex))
  (define (next-island-prefix!)
    (let ([t (page-islands)])
      (and t
           (with-mutex island-counts-lock
             (let ([n (hashtable-ref island-counts t 0)])
               (hashtable-set! island-counts t (+ n 1))
               (format "~a~a-"
                       (or (island-prefix-base)
                           (let ([pg (current-page)])
                             (if (and pg (string? (page-info-url pg)))
                                 (string-append "r" (string-downcase (number->string (modulo (string-hash (page-info-url pg)) 1679616) 36)) "-")
                                 "r")))
                       n))))))

  ;; chezstro-7ua
  ;; Component CSS collected while rendering the current page: deduplicated,
  ;; in first-use order, injected into <head> by the builder.
  (define page-styles (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread

  ;; chezstro-l56: an entry is CSS, or (id . css) for a <style> of its own
  (define (make-style-collector) (cons (make-hashtable equal-hash equal?) '()))

  (define (note-style! css)
    (let ([c (page-styles)])
      (when (and c (not (hashtable-ref (car c) css #f)))
        (hashtable-set! (car c) css #t)
        (set-cdr! c (cons css (cdr c))))))

  (define (collected-styles c) (if c (reverse (cdr c)) '()))

  (define config-ref
    (case-lambda
      [(key) (config-ref key #f)]
      [(key default) (alist-ref (current-config) key default)]))

  (define (src-path . parts) (apply path-join (current-root) "src" parts))
  ;; chezstro-ui2.3: CSS and compiled JS are minified in builds (not dev),
  ;; unless (minify . #f)
  (define (minify-output?) (and (not (current-dev?)) (config-ref 'minify #t) #t))
  ;; chezstro-pfu.1
  ;; Per-request (per-page, in a build) values that middleware hands to
  ;; pages, layouts and components, like Astro.locals.
  (define current-locals (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread
  (define (make-locals) (make-eq-hashtable))

  (define local-ref
    (case-lambda
      [(key) (local-ref key #f)]
      [(key default)
       (let ([t (current-locals)]) (if t (hashtable-ref t key default) default))]))

  (define (local-set! key value)
    (let ([t (current-locals)])
      (unless t (error 'local-set! "only available in middleware and while rendering a page"))
      (hashtable-set! t key value)))

  ;; -> alist of every local, sorted by key
  (define (locals)
    (let ([t (current-locals)])
      (if t
          (let-values ([(ks vs) (hashtable-entries t)])
            (sort (lambda (a b) (string<? (symbol->string* (car a)) (symbol->string* (car b))))
                  (map cons (vector->list ks) (vector->list vs))))
          '())))

  (define (symbol->string* x) (if (symbol? x) (symbol->string x) (format "~s" x)))
  )
