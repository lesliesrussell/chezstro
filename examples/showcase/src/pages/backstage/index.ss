;; chezstro-i45
;; Crew only: the middleware sends anyone without a crew session to the login.
(define prerender #f)
(define who (local-ref 'crew))
(define logged-out (action-result 'logout))

(if logged-out
    (redirect (href "/") 303)   ; after a POST, as the login does
    `(Base (@ (title "Backstage"))
       (section (@ (class "mx-auto max-w-3xl px-5 py-16"))
         (h1 (@ (class "shout text-8xl")) "Backstage")
         (p (@ (class "mt-4 text-lg")) "Welcome back, " ,who ". The session id rotated when you logged in.")
         (ul (@ (class "mt-8 grid gap-4 md:grid-cols-2"))
           (li (@ (class "card p-5")) (p (@ (class "display text-2xl text-lime")) "Capacity") (p ,(number->string (env-get 'CAPACITY)) " wristbands"))
           (li (@ (class "card p-5")) (p (@ (class "display text-2xl text-lime")) "Encore votes") (p "See the " (a (@ (href ,(href "/live/")) (class "underline")) "live page"))))
         (form (@ (method "post") (action ,(action-url 'logout)) (class "mt-10"))
           (button (@ (class "btn btn-ghost")) "Log out")))))
