;; chezstro-jvb
;; Layout for blog posts and markdown pages (`layout: Post` in frontmatter).
(define-component (Post title date description [tags '()] [headings '()])
  `(Base (@ (title ,title) (description ,(or description title)))
     (article (@ (class "post"))
       (header
         (h1 ,title)
         ,(if date `(p (@ (class "meta")) (time (@ (datetime ,date)) ,(format-date date))) '())
         (TagList (@ (tags ,tags))))
       ,(let ([toc (filter (lambda (h) (= (alist-ref h 'depth) 2)) headings)])
          (if (null? toc)
              '()
              `(nav (@ (class "toc")) (strong "On this page")
                 (ul ,@(map (lambda (h) `(li (a (@ (href ,(string-append "#" (alist-ref h 'slug)))) ,(alist-ref h 'text))))
                            toc)))))
       (div (@ (class "prose")) (slot)))))
