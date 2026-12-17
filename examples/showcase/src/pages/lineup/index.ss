;; chezstro-i45
;; Every act, filtered by a React island that the build renders to HTML (so
;; the list is there without JavaScript) and the browser hydrates.
(define (stage-name e) (entry-ref (get-entry (entry-ref e 'stage)) 'name))

(define acts
  (map (lambda (a)
         `((slug . ,(entry-slug a))
           (name . ,(entry-ref a 'name))
           (genre . ,(entry-ref a 'genre))
           (origin . ,(entry-ref a 'origin))
           (day . ,(entry-ref a 'day))
           (stage . ,(stage-name a))
           (href . ,(href (string-append "/lineup/" (entry-slug a) "/")))
           (art . ,(image-url (entry-ref a 'image) 600 "webp"))
           (headliner . ,(entry-ref a 'headliner))))
       (sort-by 'name (get-collection "artists"))))

`(Base (@ (title "Lineup") (description "Every act at SLAMBANG 2027."))
   (section (@ (class "mx-auto max-w-6xl px-5 py-16"))
     (h1 (@ (class "shout text-8xl md:text-[10rem]")) "Lineup")
     (p (@ (class "mt-4 max-w-2xl text-lg text-white/75"))
        "Pick a day or search. Or let fate choose: " (a (@ (href ,(href "/surprise/")) (class "text-lime underline") (data-prefetch "false")) "surprise me") ".")
     ;; chezstro-88b.5: a Scheme island, hydrated by chez-wasm
     (div (@ (class "mt-10"))
       (h2 (@ (class "display text-3xl")) "Can't decide? Let fate pick.")
       (div (@ (class "mt-4"))
         (island (@ (component "FatePicker") (framework "scheme") (client "visible") (props ((acts . ,acts)))))))
     (div (@ (class "mt-10"))
       (island (@ (component "LineupFilter") (framework "react") (client "visible") (props ((acts . ,(list->vector acts)))))))))
