;; chezstro-r4d.1
;; Docs grouped by section (config `sections`), sorted by `order`.
(define (docs-in-order)
  (let ([sections (config-ref 'sections '())]
        [docs (get-collection "docs")])
    (define (rank e)
      (let loop ([s sections] [i 0])
        (cond [(null? s) i] [(string=? (car s) (entry-ref e 'section)) i] [else (loop (cdr s) (+ i 1))])))
    (sort (lambda (a b)
            (or (< (rank a) (rank b))
                (and (= (rank a) (rank b)) (< (entry-ref a 'order) (entry-ref b 'order)))))
          docs)))

(define (doc-href e) (href (string-append "/docs/" (entry-slug e) "/")))

(define-component (Sidebar [current #f])
  (let* ([docs (docs-in-order)]
         [names (let loop ([ds docs] [acc '()])
                  (cond [(null? ds) (reverse acc)]
                        [(member (entry-ref (car ds) 'section) acc) (loop (cdr ds) acc)]
                        [else (loop (cdr ds) (cons (entry-ref (car ds) 'section) acc))]))])
    `(nav (@ (class "sidebar") (aria-label "Documentation"))
       ,@(map (lambda (name)
                `(div (@ (class "group"))
                   (h2 ,name)
                   (ul ,@(map (lambda (e)
                                `(li (a (@ (href ,(doc-href e))
                                           (aria-current ,(and current (string=? current (entry-slug e)) "page")))
                                        ,(entry-ref e 'title))))
                              (filter (lambda (e) (string=? (entry-ref e 'section) name)) docs)))))
              names)
       (style "
.sidebar h2 { font-size: 0.75rem; text-transform: uppercase; letter-spacing: 0.1em; color: var(--muted); margin: 1.5rem 0 0.4rem; }
.group:first-child h2 { margin-top: 0; }
ul { list-style: none; margin: 0; padding: 0; }
a { display: block; padding: 0.3rem 0.75rem; border-radius: 6px; color: var(--ink); text-decoration: none; font-size: 0.95rem; }
a:hover { background: var(--hover); }
a[aria-current] { background: var(--accent-soft); color: var(--accent); font-weight: 600; }
"))))
