;; chezstro-i45
;; Rendered per request: a form that posts to the buy-tickets action, and the
;; cart kept in this visitor's session.
(define prerender #f)

(define tiers
  '(("day" "Day pass" 89 "One day, every stage.")
    ("weekend" "Weekend pass" 179 "Friday to Sunday. The best value.")
    ("backstage" "Backstage bundle" 420 "Weekend, plus a wristband the crew won't stop you with.")))

(define bought (action-result 'buy-tickets))
(define cleared (action-result 'clear-cart))
(define err (and bought (alist-ref bought 'error #f)))
;; after a successful post the page redirects (303), so a refresh doesn't buy
;; twice; what happened waits in the session for the next page
(define done (and (or (and bought (alist-ref bought 'data #f)) (and cleared (alist-ref cleared 'data #f)))
                  (begin (session-set! 'flash (if bought `((added . ,(alist-ref bought 'data))) '((cleared . #t))))
                         #t)))
(define flash (and (not done) (let ([f (session-get 'flash #f)]) (when f (session-delete! 'flash)) f)))
(define ok (and flash (alist-ref flash 'added #f)))
(define cart (session-get 'cart '()))
(define buyer (session-get 'name #f))
;; after an error the form keeps what was sent
(define (sent field default) (if err (or (request-form field) default) default))
(define (tier-info id) (assoc id tiers))
(define total (fold-left (lambda (sum l) (+ sum (* (alist-ref l 'qty) (caddr (tier-info (alist-ref l 'tier)))))) 0 cart))
(define field-error (lambda (f) (and err (alist-ref* err 'fields f))))

(set-header! "Cache-Control" "private, no-store")

(if done
    (redirect (href "/tickets/") 303)
`(Base (@ (title "Tickets") (description "Day passes, weekend passes and backstage bundles."))
   (section (@ (class "mx-auto grid max-w-6xl gap-12 px-5 py-16 md:grid-cols-[3fr_2fr]"))
     (div
       (h1 (@ (class "shout text-8xl md:text-[9rem]")) "Tickets")
       ,(cond
          [ok `(div (@ (class "card mt-8 border-lime p-6") (data-celebrate "") (role "status"))
                (p (@ (class "display text-3xl text-lime")) "You're going!")
                (p ,(number->string (alist-ref ok 'qty)) " × " ,(cadr (tier-info (alist-ref ok 'tier))) " added to your cart."))]
          [err `(div (@ (class "card mt-8 border-hot p-6") (role "alert"))
                 (p (@ (class "display text-2xl text-hot")) "Not quite")
                 (p ,(alist-ref err 'message)))]
          [(and flash (alist-ref flash 'cleared #f)) '(p (@ (class "mt-8 text-white/70") (role "status")) "Cart cleared.")]
          [else '()])
       (form (@ (method "post") (action ,(action-url 'buy-tickets)) (class "mt-10 space-y-8"))
         (fieldset
           (legend (@ (class "display text-2xl")) "Pick a pass")
           (div (@ (class "mt-4 grid gap-4 md:grid-cols-3"))
             ,@(map (lambda (t)
                      `(label (@ (class "tier card block cursor-pointer p-5"))
                         (input (@ (type "radio") (name "tier") (value ,(car t)) (required #t) (checked ,(equal? (car t) (sent "tier" "weekend"))) (class "sr-only")))
                         (span (@ (class "display block text-2xl")) ,(cadr t))
                         (span (@ (class "mt-1 block text-3xl text-lime")) "€" ,(number->string (caddr t)))
                         (span (@ (class "mt-2 block text-sm text-white/65")) ,(cadddr t))))
                    tiers)))
         (div (@ (class "grid gap-6 md:grid-cols-2"))
           (label (@ (class "block"))
             (span (@ (class "font-bold")) "Your name")
             (input (@ (name "name") (required #t) (minlength "2") (autocomplete "name") (value ,(sent "name" (or buyer ""))) (class "field")))
             ,(if (field-error 'name) `(span (@ (class "text-hot text-sm")) ,(field-error 'name)) '()))
           (label (@ (class "block"))
             (span (@ (class "font-bold")) "How many")
             (input (@ (name "qty") (type "number") (min "1") (max "8") (value ,(sent "qty" "2")) (class "field")))
             ,(if (field-error 'qty) `(span (@ (class "text-hot text-sm")) ,(field-error 'qty)) '())))
         (button (@ (class "btn") (data-confetti "")) "Add to cart")))
     (aside
       (div (@ (class "card sticky top-24 p-6"))
         (h2 (@ (class "display text-3xl")) ,(if buyer (string-append buyer "'s cart") "Your cart"))
         ,(if (null? cart)
              '(p (@ (class "mt-3 text-white/60")) "Empty, for now.")
              `(div
                 (ul (@ (class "mt-4 space-y-2"))
                   ,@(map (lambda (l) `(li (@ (class "flex justify-between"))
                                         (span ,(number->string (alist-ref l 'qty)) " × " ,(cadr (tier-info (alist-ref l 'tier))))
                                         (span "€" ,(number->string (* (alist-ref l 'qty) (caddr (tier-info (alist-ref l 'tier))))))))
                          cart))
                 (p (@ (class "mt-4 flex justify-between border-t border-white/15 pt-4 text-xl font-bold"))
                    (span "Total") (span (@ (class "text-lime")) "€" ,(number->string total)))
                 (form (@ (method "post") (action ,(action-url 'clear-cart)) (class "mt-4"))
                   (button (@ (class "text-sm underline")) "Clear the cart"))))
         (p (@ (class "mt-6 text-xs text-white/50"))
            "Kept on the server in your session; the browser holds only a random id. "
            "The badge in the header is a server island reading the same session."))))
   (style "
     .field { display: block; width: 100%; margin-top: .4rem; padding: .7rem 1rem; border-radius: .8rem; background: var(--color-night); border: 1px solid #ffffff33; }
     .tier:has(input:checked) { border-color: var(--color-lime); box-shadow: 0 0 0 3px #c4ff2e55; }
     .tier:has(input:focus-visible) { outline: 3px solid var(--color-lime); }
   ")))
