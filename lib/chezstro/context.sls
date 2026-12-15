#!chezscheme
;; chezstro-jvb
;; Build-wide state, shared by the builder and the page-facing API.
(library (chezstro context)
  (export current-root current-config current-dev? current-page current-out-dir current-route
          config-ref src-path page-islands note-island!
          page-styles make-style-collector note-style! collected-styles
          make-page-info page-info? page-info-file page-info-url page-info-params page-info-props)
  (import (chezscheme) (chezstro util))

  ;; Absolute (or cwd-relative) project directory being built.
  (define current-root (make-parameter "."))
  ;; Alist read from chezstro.config.ss merged over defaults.
  (define current-config (make-parameter '()))
  ;; chezstro-6a7: while get-static-paths runs, (route-file . params->url).
  (define current-route (make-parameter #f))

  ;; chezstro-7n4: output directory of the running build (#f outside builds).
  (define current-out-dir (make-parameter #f))
  ;; #t while serving with `chezstro dev`.
  (define current-dev? (make-parameter #f))

  (define-record-type page-info
    (fields file url params props))

  ;; The page currently being rendered (a page-info), or #f.
  (define current-page (make-parameter #f))

  ;; Names of islands rendered on the current page (hashtable used as a set).
  (define page-islands (make-parameter #f))

  (define (note-island! name)
    (let ([t (page-islands)])
      (when t (hashtable-set! t name #t))))

  ;; chezstro-7ua
  ;; Component CSS collected while rendering the current page: deduplicated,
  ;; in first-use order, injected into <head> by the builder.
  (define page-styles (make-parameter #f))

  (define (make-style-collector) (cons (make-hashtable string-hash string=?) '()))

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
  )
