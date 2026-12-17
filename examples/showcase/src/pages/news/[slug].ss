;; chezstro-i45
;; One post. The body may be Markdown, MDX or Markdoc: render-entry doesn't mind.
(define (get-static-paths)
  (map (lambda (n) (static-path `((slug . ,(entry-slug n))) `((post . ,n))))
       (get-collection "news")))

(define post (prop 'post))
(define author (get-entry (entry-ref post 'author)))

`(Article (@ (title ,(entry-ref post 'title))
             (summary ,(entry-ref post 'summary))
             (kicker ,(string-append (format-date (entry-ref post 'date) 'long) " · " (entry-ref author 'name)))
             (headings ,(entry-headings post)))
   ,@(render-entry post)
   (p (@ (class "mt-12 flex flex-wrap gap-2")) ,@(map (lambda (t) `(span (@ (class "chip")) "#" ,t)) (entry-ref post 'tags))))
