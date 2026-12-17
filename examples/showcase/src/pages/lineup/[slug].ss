;; chezstro-i45
;; One page per act, from the collection. References lead to the stage and
;; to the act's sets; drafts appear only in `chezstro dev`.
(define (get-static-paths)
  (map (lambda (a) (static-path `((slug . ,(entry-slug a))) `((act . ,a))))
       (get-collection "artists")))

(define act (prop 'act))
(define slug (entry-slug act))
(define stage (get-entry (entry-ref act 'stage)))
(define my-sets
  (sort-by 'start
           (filter (lambda (s) (string=? (reference-id (entry-ref s 'artist)) (entry-id act)))
                   (get-collection "sets"))))

`(Base (@ (title ,(entry-ref act 'name)) (description ,(string-append (entry-ref act 'name) ", " (entry-ref act 'genre) " from " (entry-ref act 'origin) ".")))
   (article (@ (class "mx-auto grid max-w-6xl gap-12 px-5 py-16 md:grid-cols-[5fr_6fr]"))
     (div
       (Picture (@ (src ,(entry-ref act 'image)) (alt ,(string-append "Poster art for " (entry-ref act 'name)))
                   (width 700) (widths (350 700 1050)) (formats ("avif" "webp")) (loading "eager")
                   (class "w-full rounded-3xl") (transition-name ,(string-append "art-" slug))))
       ,(if (entry-draft? act) '(p (@ (class "mt-4 chip")) "Draft: dev only") '()))
     (div
       (p (@ (class "chip")) ,(entry-ref act 'genre) " · " ,(entry-ref act 'origin))
       (h1 (@ (class "shout mt-4 text-7xl md:text-9xl") (transition-name ,(string-append "name-" slug))) ,(entry-ref act 'name))
       (div (@ (class "prose mt-8")) ,@(render-entry act))
       (h2 (@ (class "display mt-12 text-4xl text-lime")) "Catch them")
       (ul (@ (class "mt-4 space-y-3"))
         ,@(map (lambda (s)
                  (let ([st (get-entry (entry-ref s 'stage))])
                    `(li (@ (class "card flex items-center justify-between p-4"))
                       (span (strong (@ (class "capitalize")) ,(entry-ref s 'day)) " · " ,(entry-ref s 'start) "–" ,(entry-ref s 'end))
                       (span (@ (class "chip")) ,(entry-ref st 'name)))))
                my-sets))
       (p (@ (class "mt-8 text-white/70")) "Home stage: " (strong ,(entry-ref stage 'name)) ". " ,(entry-ref stage 'vibe))
       (p (@ (class "mt-8 flex flex-wrap gap-2"))
          ,@(map (lambda (t) `(span (@ (class "chip")) "#" ,t)) (entry-ref act 'tags)))
       (p (@ (class "mt-10")) (a (@ (href ,(href "/lineup/")) (class "btn btn-ghost")) "← The whole lineup")))))
