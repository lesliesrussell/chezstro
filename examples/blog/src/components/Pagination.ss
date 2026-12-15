;; chezstro-6a7
;; Prev / "page k of n" / next links for a `page` prop from paginate.
(define-component (Pagination page)
  (let ([url (lambda (k) (alist-ref* page 'url k))])
    (if (= (alist-ref page 'last-page) 1)
        '()
        `(nav (@ (class "pagination") (aria-label "Pagination"))
           ,(if (url 'prev) `(a (@ (href ,(url 'prev)) (rel "prev")) "← Newer") '(span))
           (span ,(format "Page ~a of ~a" (alist-ref page 'current-page) (alist-ref page 'last-page)))
           ,(if (url 'next) `(a (@ (href ,(url 'next)) (rel "next")) "Older →") '(span))
           (style "
             nav { display: flex; justify-content: space-between; align-items: center;
                   margin: 2rem 0; font-size: 0.95rem; color: var(--muted); }
             a { text-decoration: none; }")))))
