;; chezstro-i45
;; Rendered per visitor, as a server island: reads the session's cart. Its
;; HTML arrives after the page, where the CSP has no hash for an inline
;; <style>, so its look is in global.css (.cart-count).
(define-component (CartBadge [label "Tickets"])
  (let* ([cart (session-get 'cart '())]
         [n (fold-left (lambda (sum line) (+ sum (alist-ref line 'qty 0))) 0 cart)])
    `(a (@ (href ,(href "/tickets/")) (class "btn px-4 py-2 text-sm md:px-[1.4rem] md:py-[.8rem] md:text-base"))
        ,label
        ,(if (> n 0) `(span (@ (class "cart-count")) ,(number->string n)) '()))))
