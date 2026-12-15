;; chezstro-jvb
(define (get-static-paths)
  (let* ([posts (get-collection "blog" (lambda (e) (not (entry-ref e 'draft))))]
         [tags (fold-left (lambda (acc e)
                            (fold-left (lambda (acc t) (if (member t acc) acc (cons t acc))) acc (entry-ref e 'tags)))
                          '() posts)])
    (map (lambda (t)
           (static-path `((tag . ,(slugify t)))
                        `((name . ,t) (posts . ,(filter (lambda (e) (member t (entry-ref e 'tags))) posts)))))
         tags)))

`(Base (@ (title ,(string-append "#" (prop 'name))))
   (h1 "Posts tagged " (code "#" ,(prop 'name)))
   (ul (@ (class "post-list")) ,@(map (lambda (p) `(PostCard (@ (post ,p)))) (prop 'posts))))
