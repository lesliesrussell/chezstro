#!chezscheme
;; chezstro-jvb
;; Build-wide state, shared by the builder and the page-facing API.
(library (chezstro context)
  (export current-root current-config current-dev? current-page
          config-ref src-path page-islands note-island!
          make-page-info page-info? page-info-file page-info-url page-info-params page-info-props)
  (import (chezscheme) (chezstro util))

  ;; Absolute (or cwd-relative) project directory being built.
  (define current-root (make-parameter "."))
  ;; Alist read from chezstro.config.ss merged over defaults.
  (define current-config (make-parameter '()))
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

  (define config-ref
    (case-lambda
      [(key) (config-ref key #f)]
      [(key default) (alist-ref (current-config) key default)]))

  (define (src-path . parts) (apply path-join (current-root) "src" parts))
  )
