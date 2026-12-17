;; chezstro-i45
(rss-feed
  `((title . "SLAMBANG 2027")
    (description . "News from the loudest weekend in Port Chez")
    (language . "en")
    (items . ,(map (lambda (n)
                     `((title . ,(entry-ref n 'title))
                       (link . ,(string-append "/news/" (entry-slug n) "/"))
                       (pub-date . ,(entry-ref n 'date))
                       (description . ,(entry-ref n 'summary))
                       (author . ,(string-append "press@slambang.example (" (entry-ref (get-entry (entry-ref n 'author)) 'name) ")"))   ; RSS wants an email
                       (categories . ,(entry-ref n 'tags))))
                   (sort-by 'date (get-collection "news") string>?)))))
