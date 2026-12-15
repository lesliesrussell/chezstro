;; chezstro-jvb
;; Schemas for content collections. Builds fail on missing/mistyped fields.
(define-collection blog
  (title string)
  (date date)
  (description string "")
  (tags (list string) '())
  (draft boolean #f))
