;; chezstro-i45
;; Rendered per request from a live collection: who's on which stage right
;; now. A Solid island streams crowd energy; a Vue island takes encore votes.
(define prerender #f)
(set-header! "Cache-Control" "no-store")

(define now (get-live-collection 'now-playing))
(define main-stage (get-live-entry 'now-playing "main"))   ; the same request: answered from memory

`(Base (@ (title "Live") (description "Who's playing right now."))
   (section (@ (class "mx-auto max-w-6xl px-5 py-16"))
     (p (@ (class "chip")) (span (@ (class "live-dot")) "●") " On air")
     (h1 (@ (class "shout mt-4 text-8xl md:text-[9rem]")) "Live")
     ,(if main-stage
          (let ([act (get-entry (entry-ref main-stage 'artist))])
            `(p (@ (class "mt-4 text-2xl")) "On the Main Event now: "
                (a (@ (href ,(href (string-append "/lineup/" (entry-slug act) "/"))) (class "text-lime underline")) ,(entry-ref act 'name))))
          '())
     (ul (@ (class "mt-10 grid gap-6 md:grid-cols-3"))
       ,@(map (lambda (slot)
                (let ([act (get-entry (entry-ref slot 'artist))]
                      [stage (get-entry "stages" (entry-ref slot 'stage))])
                  `(li (@ (class "card overflow-hidden"))
                     (Image (@ (src ,(entry-ref act 'image)) (alt "") (width 600) (class "aspect-video w-full object-cover")))
                     (div (@ (class "p-5"))
                       (p (@ (class "text-sm uppercase tracking-widest text-lime")) ,(entry-ref stage 'name))
                       (p (@ (class "display mt-1 text-3xl")) ,(entry-ref act 'name))))))
              now))
     (p (@ (class "mt-4 text-sm text-white/50")) "The festival clock turns every four minutes: refresh to see who's up.")
     (div (@ (class "mt-12 grid gap-8 md:grid-cols-2"))
       (island (@ (component "LiveMeter") (framework "solid") (client "visible")
                  (props ((feed . ,(href "/api/pulse/"))
                          (stages . ,(list->vector (map (lambda (s) `((stage . ,(entry-ref s 'stage)) (energy . ,(entry-ref s 'energy)))) now)))))))
       (island (@ (component "SongRequest") (framework "vue") (client "idle")
                  (props ((songs . #("Return Undefined" "Hygiene (Extended)" "Unquote-Splicing" "The Long Tail Call"))
                          (base . ,(href "/")))))))
     (style "@keyframes blink { 50% { opacity: .2 } } .live-dot { color: var(--color-hot); animation: blink 1.2s steps(1) infinite; } @media (prefers-reduced-motion: reduce) { .live-dot { animation: none; } }")))
