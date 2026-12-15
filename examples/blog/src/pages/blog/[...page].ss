;; chezstro-jvb
;; chezstro-6a7: /blog/, /blog/2/, ... one page per `per-page` posts.
(define (get-static-paths)
  (paginate (sort-by 'date (get-collection "blog" (lambda (e) (not (entry-ref e 'draft)))) string>?)
            1))

(define page (prop 'page))

`(Base (@ (title ,(if (= (alist-ref page 'current-page) 1) "Blog"
                      (format "Blog · page ~a" (alist-ref page 'current-page)))))
   (h1 "Blog")
   (ul (@ (class "post-list")) ,@(map (lambda (p) `(PostCard (@ (post ,p)))) (alist-ref page 'data)))
   (Pagination (@ (page ,page))))
