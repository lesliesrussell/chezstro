;; chezstro-r4d.1
;; The whole site: one page. Add files to src/pages to add routes.
`(html (@ (lang "en"))
   (head
     (meta (@ (charset "utf-8")))
     (meta (@ (name "viewport") (content "width=device-width, initial-scale=1")))
     (link (@ (rel "icon") (type "image/svg+xml") (href ,(href "/favicon.svg"))))
     (title ,(config-ref 'title "chezstro")))
   (body
     (h1 ,(config-ref 'title "chezstro"))))
