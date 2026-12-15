;; chezstro-jvb
(define-component (TagList [tags '()])
  (if (null? tags)
      '()
      `(ul (@ (class "tags"))
         ,@(map (lambda (t) `(li (a (@ (href ,(href (string-append "/tags/" (slugify t) "/")))) "#" ,t))) tags)
         ;; chezstro-7ua
         (style "
           ul { list-style: none; padding: 0; display: flex; gap: 0.5rem; flex-wrap: wrap; }
           a { font-size: 0.85rem; text-decoration: none; background: var(--code-bg); padding: 0.1rem 0.5rem; border-radius: 999px; }"))))
