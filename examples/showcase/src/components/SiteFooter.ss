;; chezstro-i45
;; The footer: crew from a glob-loaded collection, the forecast from a
;; procedure loader, and links to the odder corners of the site.
(define-component (SiteFooter)
  `(footer (@ (class "mt-24 border-t border-white/10 bg-night"))
     (div (@ (class "mx-auto grid max-w-6xl gap-10 px-5 py-14 md:grid-cols-3"))
       (div
         (p (@ (class "display text-4xl")) "SLAM" (span (@ (class "text-hot")) "BANG"))
         (p (@ (class "mt-3 text-white/70")) "16–18 July 2027 · Port Chez")
         (p (@ (class "mt-6 text-sm text-white/60")) "Built with chezstro, in Chez Scheme. "
            (a (@ (href ,(href "/built-with/")) (class "underline hover:text-lime")) "How this site works") "."))
       (div
         (p (@ (class "display text-xl text-lime")) "The forecast")
         (ul (@ (class "mt-3 space-y-1 text-sm text-white/80"))
           ,@(map (lambda (f)
                    `(li (strong (@ (class "capitalize")) ,(entry-ref f 'day)) " · " ,(number->string (entry-ref f 'high)) "°C, " ,(entry-ref f 'sky)))
                  (get-collection "forecast"))))
       (div
         (p (@ (class "display text-xl text-lime")) "The crew")
         (ul (@ (class "mt-3 space-y-1 text-sm text-white/80"))
           ,@(map (lambda (c) `(li ,(entry-ref c 'name) (span (@ (class "text-white/50")) " — " ,(entry-ref c 'role))))
                  (sort-by 'name (get-collection "crew"))))
         (p (@ (class "mt-5 flex flex-wrap gap-4 text-sm"))
           (a (@ (href ,(href "/rss.xml")) (class "underline")) "RSS")
           (a (@ (href ,(href "/about/")) (class "underline")) "About")
           (a (@ (href ,(href "/legacy/")) (class "underline")) "The 1999 site")
           (a (@ (href ,(href "/backstage/")) (class "underline")) "Backstage"))))))
