;; chezstro-r4d.1
;; A reading layout for Markdown pages (`layout: Prose`). It receives the
;; frontmatter fields as props, plus `headings` and `url`.
(define-component (Prose title [description #f])
  `(Layout (@ (title ,title) (description ,description))
     (main (@ (class "prose")) (slot))))
