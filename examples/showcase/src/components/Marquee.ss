;; chezstro-i45
;; A ribbon of names that scrolls sideways (and stands still for readers who
;; prefer less motion). The list is written twice so the loop is seamless.
(define-component (Marquee items)
  (let ([row (lambda (hidden?)
               `(ul (@ (class "flex shrink-0 gap-10 pr-10") (aria-hidden ,(and hidden? "true")))
                  ,@(map (lambda (s) `(li (@ (class "display whitespace-nowrap text-5xl md:text-7xl")) ,s (span (@ (class "text-hot")) " ✶"))) items)))])
    `(div (@ (class "marquee overflow-hidden border-y-4 border-lime bg-lime py-4 text-ink"))
       (div (@ (class "marquee-track flex w-max")) ,(row #f) ,(row #t)))))
