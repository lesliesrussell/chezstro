;; chezstro-i45
;; A stage's name from its id: {% stage id="main" /%} in Markdoc.
(define-component (StageBadge id)
  (let ([stage (get-entry "stages" id)])
    `(span (@ (class "chip")) ,(if stage (entry-ref stage 'name) id))))
