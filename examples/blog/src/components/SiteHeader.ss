;; chezstro-jvb
(define nav-links '(("/" . "Home") ("/blog/" . "Blog") ("/about/" . "About") ("/rss.xml" . "RSS")))

(define-component (SiteHeader)
  `(header (@ (class "site-header"))
     (a (@ (class "brand") (href ,(href "/"))) "λ chezstro")
     (nav ,@(map (lambda (l)
                   `(a (@ (href ,(href (car l)))
                          (class ,(class-list (cons (string=? (current-url) (car l)) "active"))))
                       ,(cdr l)))
                 nav-links))))
