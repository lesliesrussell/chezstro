;; chezstro-jvb
(define-component (TagList [tags '()])
  (if (null? tags)
      '()
      `(ul (@ (class "tags"))
         ,@(map (lambda (t) `(li (a (@ (href ,(href (string-append "/tags/" (slugify t) "/")))) "#" ,t))) tags))))
