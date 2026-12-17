;; chezstro-i45
;; Rendered per visitor, as a server island: reads the session's cart. Its
;; HTML arrives after the page, where the CSP has no hash for an inline
;; <style>, so its look is in global.css (.cart-count).
(define-component (CartBadge [label "Tickets"])
  (let* ([cart (session-get 'cart '())]
         [n (fold-left (lambda (sum line) (+ sum (alist-ref line 'qty 0))) 0 cart)])
    `(a (@ (href ,(href "/tickets/")) (class "btn px-4 py-2 text-sm md:px-[1.4rem] md:py-[.8rem] md:text-base")
           ;; read as "Tickets, 3 in your cart" rather than "Tickets3"
           (aria-label ,(and (> n 0) (format (if (equal? label "Billets") "~a, ~a dans le panier" "~a, ~a in your cart") label n))))
        ,label
        ,(if (> n 0) `(span (@ (class "cart-count")) ,(number->string n)) '()))))
