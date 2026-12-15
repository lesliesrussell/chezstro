;; chezstro-jvb
;; A summary card for a blog entry: (PostCard (@ (post ,entry)))
(define-component (PostCard post)
  `(li (@ (class "post-card"))
     (a (@ (href ,(href (string-append "/blog/" (entry-slug post) "/"))))
        (h3 ,(entry-ref post 'title)))
     (p (@ (class "meta")) (time ,(format-date (entry-ref post 'date) 'short)))
     (p ,(entry-ref post 'description ""))))
