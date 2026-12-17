;; chezstro-i45
;; English / Français for the page you're on. Pages with no French version
;; fall back to English (the config's i18n fallback).
(define-component (LangSwitch)
  `(div (@ (class "flex text-xs font-bold") (role "group") (aria-label "Language"))
     ,@(map (lambda (loc label)
              `(a (@ (href ,(if (member (current-url) '("/404.html" "/500.html")) (locale-url loc "/") (locale-url loc))) (lang ,loc) (hreflang ,loc) (data-prefetch "false")
                     (class ,(class-list "px-2 py-1 rounded-full" (cons (equal? loc (current-locale)) "bg-white/15 text-lime"))))
                  ,label))
            '("en" "fr") '("EN" "FR"))))
