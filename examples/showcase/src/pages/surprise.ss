;; chezstro-i45
;; The middleware rewrites this URL to a random act's page, so a visitor never
;; sees this one; it's here so the route exists (middleware runs for routes).
(define prerender #f)
`(Base (@ (title "Surprise"))
   (section (@ (class "mx-auto max-w-3xl px-5 py-28 text-center"))
     (h1 (@ (class "shout text-8xl")) "Surprise!")
     (p (@ (class "mt-6")) (a (@ (href ,(href "/lineup/")) (class "btn")) "Pick an act yourself"))))
