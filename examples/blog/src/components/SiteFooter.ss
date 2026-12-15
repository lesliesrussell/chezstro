;; chezstro-jvb
(define-component (SiteFooter)
  `(footer (@ (class "site-footer"))
     (p "Built with Chez Scheme " ,(let ([v (scheme-version)]) (substring v (string-length "Chez Scheme Version ") (string-length v)))
        " and zero JavaScript by default.")))
