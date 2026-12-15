;; chezstro-jvb
;; An endpoint: rss.xml.ss -> /rss.xml. Returning SXML renders it as XML.
(define posts
  (sort-by 'date (get-collection "blog" (lambda (e) (not (entry-ref e 'draft)))) string>?))

`(rss (@ (version "2.0"))
   (channel
     (title "Chezstro Blog")
     (link ,(site-url "/"))
     (description "Notes from a static site generator written in Scheme.")
     ,@(map (lambda (p)
              (let ([link (site-url (string-append "/blog/" (entry-slug p) "/"))])
                `(item (title ,(entry-ref p 'title))
                       (link ,link)
                       (guid ,link)
                       (description ,(entry-ref p 'description))
                       (pubDate ,(format-date (entry-ref p 'date) 'rfc822)))))
            posts)))
