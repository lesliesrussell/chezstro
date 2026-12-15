;; chezstro-jvb
(define posts
  (sort-by 'date (get-collection "blog" (lambda (e) (not (entry-ref e 'draft)))) string>?))

`(Base (@ (title "Blog"))
   (h1 "Blog")
   (ul (@ (class "post-list")) ,@(map (lambda (p) `(PostCard (@ (post ,p)))) posts)))
