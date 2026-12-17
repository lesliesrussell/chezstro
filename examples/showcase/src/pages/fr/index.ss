;; chezstro-i45
;; La page d'accueil en français. Les pages non traduites renvoient vers
;; l'anglais (le repli i18n de la config).
`(Base (@ (title #f) (description "Trois jours, trois scènes, zéro silence."))
   (section (@ (class "relative overflow-hidden"))
     (Picture (@ (src "hero.jpg") (alt "") (widths (800 1600)) (sizes "100vw") (formats ("avif" "webp"))
                 (loading "eager") (class "absolute inset-0 h-full w-full object-cover opacity-50")))
     (div (@ (class "relative mx-auto max-w-6xl px-5 pt-32 pb-24"))
       (p (@ (class "chip")) "16–18 juillet 2027 · Port Chez")
       (h1 (@ (class "shout mt-6 text-[22vw] md:text-[13rem]")) "Slam" (br) "bang")
       (p (@ (class "mt-6 max-w-xl text-2xl")) "Trois jours. Trois scènes. Huit groupes qui ne croient pas au bouton du volume.")
       (div (@ (class "mt-10 flex flex-wrap gap-3"))
         (a (@ (href ,(locale-url "fr" "/tickets/")) (class "btn")) "Billets")
         (a (@ (href ,(locale-url "fr" "/lineup/")) (class "btn btn-ghost")) "Le programme")))))
