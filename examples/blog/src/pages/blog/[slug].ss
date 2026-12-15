;; chezstro-jvb
(define (get-static-paths)
  (map (lambda (e) (static-path `((slug . ,(entry-slug e))) `((entry . ,e))))
       (get-collection "blog" (lambda (e) (not (entry-ref e 'draft))))))

(define entry (prop 'entry))

`(Post (@ (title ,(entry-ref entry 'title))
          (date ,(entry-ref entry 'date))
          (description ,(entry-ref entry 'description))
          (tags ,(entry-ref entry 'tags))
          (headings ,(entry-headings entry))
          (slug ,(entry-slug entry)))
   ,@(render-entry entry))
