;; chezstro-jvb
;; Compile every library; any compiler warning (unbound variable, wrong
;; argument count, ...) fails the lint.
(import (chezscheme))
(define warned 0)
(with-exception-handler
  (lambda (c)
    (if (warning? c)
        (begin (set! warned (+ warned 1)) (display-condition c) (newline))
        (raise c)))
  (lambda ()
    (for-each
      (lambda (lib) (eval `(import ,lib)))
      '((chezstro util) (chezstro html) (chezstro json) (chezstro frontmatter)
        (chezstro markdown) (chezstro context) (chezstro components) (chezstro content)
        (chezstro router) (chezstro runtime) (chezstro css) (chezstro images) (chezstro highlight) (chezstro api) (chezstro build) (chezstro server)
        (chezstro redirects) (chezstro check) (chezstro i18n) (chezstro integrations)
        (chezstro scaffold) (chezstro deploy)
        (chezstro session) (chezstro actions) (chezstro gzip) (chezstro env) (chezstro sodium) (chezstro server-islands) (chezstro fonts) (chezstro island-ssr) (chezstro island-modules) (chezstro assets) (chezstro csp) (chezstro container)))))  ; chezstro-ui2.12  ; chezstro-ui2.8  ; chezstro-ui2.2  ; chezstro-ui2.1  ; chezstro-2tg.1  ; chezstro-2tg.5  ; chezstro-pfu.4  ; chezstro-pfu.7.3, chezstro-pfu.5  ; chezstro-pfu.3, chezstro-pfu.2  ; chezstro-s5o, chezstro-dx4, chezstro-x8u, chezstro-r4d.2
(printf "lint: ~a warning(s)\n" warned)
(exit (if (= warned 0) 0 1))
