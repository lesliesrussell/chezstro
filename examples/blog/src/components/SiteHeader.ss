;; chezstro-jvb
(define nav-links '(("/" . "Home") ("/blog/" . "Blog") ("/about/" . "About") ("/rss.xml" . "RSS")))

(define-component (SiteHeader)
  `(header (@ (class "site-header"))
     (a (@ (class "brand") (href ,(href "/"))) "λ chezstro")
     (nav ,@(map (lambda (l)
                   `(a (@ (href ,(href (car l)))
                          (class ,(class-list (cons (string=? (current-url) (car l)) "active"))))
                       ,(cdr l)))
                 nav-links)
          ;; chezstro-dx4: language switcher
          (span (@ (class "langs"))
            ,@(map (lambda (l)
                     `(a (@ (href ,(if (string-suffix? "404.html" (current-url)) (locale-url l "/") (locale-url l)))
                            (hreflang ,l) (lang ,l)
                            ,@(if (equal? l (current-locale)) '((aria-current "true") (class "active")) '()))
                         ,(string-upcase l)))
                   (i18n-locales))))
     ;; chezstro-7ua: these bare `a`/`nav` rules cannot leak into page content
     (style "
       header { display: flex; align-items: baseline; justify-content: space-between; gap: 1rem;
                padding: 1.5rem 0; border-bottom: 1px solid var(--rule); flex-wrap: wrap; }
       .brand { font-weight: 700; font-size: 1.2rem; text-decoration: none; color: var(--ink); }
       nav { display: flex; gap: 1rem; }
       nav a { color: var(--muted); text-decoration: none; }
       nav a.active { color: var(--ink); border-bottom: 2px solid var(--accent); }
       .langs { display: flex; gap: 0.4rem; margin-left: 0.5rem; padding-left: 1rem; border-left: 1px solid var(--rule); font-size: 0.85rem; }")))
