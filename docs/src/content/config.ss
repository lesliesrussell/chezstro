;; chezstro-r4d.1
;; Every page in src/content/docs/ must match this schema.
(define-collection docs
  (title string)
  (description string "")
  (section string "Guides")
  (order number 100)
  (draft boolean #f))
