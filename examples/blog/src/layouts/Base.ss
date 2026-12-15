;; chezstro-jvb
;; The site shell. Pages pass a title; children fill the default slot and
;; anything marked (@ (slot "head")) lands in <head>.
(define-component (Base title [description "A site built with chezstro."])
  `(html (@ (lang ,(current-locale)))  ; chezstro-dx4
     (head
       (meta (@ (charset "utf-8")))
       (meta (@ (name "viewport") (content "width=device-width, initial-scale=1")))
       (title ,(if title (string-append title " · Chezstro") "Chezstro"))
       (meta (@ (name "description") (content ,description)))
       (link (@ (rel "icon") (type "image/svg+xml") (href ,(href "/favicon.svg"))))
       (link (@ (rel "stylesheet") (href ,(href "/styles.css"))))
       (link (@ (rel "alternate") (type "application/rss+xml") (title "Chezstro Blog") (href ,(href "/rss.xml"))))
       ;; chezstro-n2v: animated page transitions + client-side navigation
       (ViewTransitions (@ (router #t)))
       (slot (@ (name "head"))))
     (body
       (SiteHeader)
       (main (slot))
       (SiteFooter))))
