;; chezstro-i45
;; The login form posts to the `login` action; on success the page redirects.
(define prerender #f)
(define result (action-result 'login))
(define next-path
  (let ([n (request-query "next")])
    ;; only paths under backstage, so the link can't send anyone elsewhere,
    ;; and nothing a header can't hold
    (if (and n (string-prefix? (href "/backstage/") n)
             (for-all (lambda (c) (char<=? #\x21 c #\x7e)) (string->list n)))
        n
        (href "/backstage/"))))

(if (and result (alist-ref result 'data #f))
    (redirect next-path 303)
    `(Base (@ (title "Crew login"))
       (section (@ (class "mx-auto max-w-md px-5 py-20"))
         (h1 (@ (class "shout text-7xl")) "Crew only")
         (p (@ (class "mt-3 text-white/70")) "The password is BACKSTAGE_PASSWORD in .env.")
         ;; the form's URL replaces the query, so it carries next along
         (form (@ (method "post") (action ,(string-append (action-url 'login) "&next=" (url-encode next-path)))
                  (class "card mt-8 space-y-5 p-6"))
           (label (@ (class "block"))
             (span (@ (class "font-bold")) "Password")
             (input (@ (type "password") (name "password") (required #t) (autocomplete "current-password")
                       (class "mt-2 block w-full rounded-xl border border-white/20 bg-ink px-4 py-3"))))
           ,(if (and result (alist-ref result 'error #f))
                `(p (@ (class "text-hot") (role "alert")) ,(alist-ref* result 'error 'message))
                '())
           (button (@ (class "btn w-full justify-center")) "Let me in")))))
