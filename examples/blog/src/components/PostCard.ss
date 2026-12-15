;; chezstro-jvb
;; A summary card for a blog entry: (PostCard (@ (post ,entry)))
(define-component (PostCard post)
  `(li (@ (class "post-card"))
     (a (@ (href ,(href (string-append "/blog/" (entry-slug post) "/"))))
        ;; chezstro-n2v: morphs into the post page's <h1>
        (h3 (@ (transition-name ,(string-append "title-" (entry-slug post)))) ,(entry-ref post 'title)))
     (p (@ (class "meta")) (time ,(format-date (entry-ref post 'date) 'short)))
     (p ,(entry-ref post 'description ""))
     ;; chezstro-7ua
     (style "
       li { padding: 1rem 0; border-bottom: 1px solid var(--rule); }
       h3 { margin: 0; }
       a { text-decoration: none; }
       p { margin: 0.25rem 0 0; }")))
