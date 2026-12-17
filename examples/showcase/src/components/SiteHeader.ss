;; chezstro-i45
;; The top bar. The cart badge is a server island: the page is built once,
;; and each visitor's ticket count is fetched from the server as it loads.
(define nav-links
  '(("/lineup/" "Lineup" "Programme")
    ("/schedule/" "Schedule" "Horaires")
    ("/news/" "News" "Actus")
    ("/live/" "Live" "En direct")
    ("/faq/" "FAQ" "FAQ")))

(define-component (SiteHeader)
  (let ([fr? (equal? (current-locale) "fr")]
        [here (strip-locale (current-url))])
    `(header (@ (class "sticky top-0 z-40 border-b border-white/10 bg-ink/80 backdrop-blur"))
       (div (@ (class "mx-auto flex max-w-6xl flex-wrap items-center gap-3 px-4 py-3 md:flex-nowrap md:gap-6 md:px-5"))
         (a (@ (href ,(if fr? (locale-url "fr" "/") (href "/"))) (class "logo display text-2xl md:text-3xl"))
            "SLAM" (span (@ (class "text-hot")) "BANG"))
         (island (@ (component "MobileMenu") (client "media") (media "(max-width: 760px)"))
           (button (@ (type "button") (class "menu-button") (aria-controls "site-nav") (aria-expanded "false") (hidden #t)) "Menu"))
         (nav (@ (id "site-nav") (aria-label "Main"))
           (ul (@ (class "flex items-center gap-5 text-sm font-bold uppercase tracking-wider"))
             ,@(map (lambda (l)
                      `(li (a (@ (href ,(if fr? (locale-url "fr" (car l)) (href (car l))))
                                 (class ,(class-list "hover:text-lime" (cons (string-prefix? (car l) here) "text-lime")))
                                 (aria-current ,(and (string-prefix? (car l) here) "page")))
                              ,(if fr? (caddr l) (cadr l)))))
                    nav-links)))
         (div (@ (class "ml-auto flex items-center gap-2 md:gap-3"))
           (LangSwitch)
           (server-island (@ (component "CartBadge") (props ((label . ,(if fr? "Billets" "Tickets")))))
             (a (@ (href ,(href "/tickets/")) (class "btn px-4 py-2 text-sm md:px-[1.4rem] md:py-[.8rem] md:text-base")) ,(if fr? "Billets" "Tickets")))))
       (style "
         .logo { text-decoration: none; letter-spacing: 0.02em; }
         @media (max-width: 760px) {
           /* before the menu loads (or without JavaScript): a row of its own */
           nav:not(.collapsible) { order: 3; flex-basis: 100%; overflow-x: auto; }
           nav.collapsible { display: none; position: absolute; inset: 100% 0 auto 0; background: var(--color-ink); padding: 1rem 1.25rem; }
           nav.collapsible.open { display: block; }
           nav.collapsible ul { flex-direction: column; align-items: flex-start; }
         }
         @media (min-width: 761px) { .menu-button { display: none; } }
         .menu-button { font-size: .8rem; font-weight: 700; text-transform: uppercase; border: 2px solid currentColor; border-radius: 999px; padding: .3rem .9rem; }
       "))))
