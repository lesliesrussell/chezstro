;; chezstro-r4d.1
;; One page per entry in src/content/docs/, with previous/next links.
(define (get-static-paths)
  (map (lambda (e) (static-path `((slug . ,(entry-slug e))) `((entry . ,e))))
       (get-collection "docs")))

(define entry (prop 'entry))
(define ordered (docs-in-order))
(define (neighbour step)
  (let loop ([ds ordered] [prev #f])
    (cond [(null? ds) #f]
          [(eq? (car ds) entry) (if (< step 0) prev (and (pair? (cdr ds)) (cadr ds)))]
          [else (loop (cdr ds) (car ds))])))
(define (pager-link e rel label)
  (if e
      `(a (@ (class ,(string-append "pager-" rel)) (rel ,rel) (href ,(doc-href e)))
          (span ,label) (strong ,(entry-ref e 'title)))
      '(span)))

`(Layout (@ (title ,(entry-ref entry 'title))
            (description ,(entry-ref entry 'description))
            (current ,(entry-slug entry))
            (headings ,(entry-headings entry)))
   (p (@ (class "section")) ,(entry-ref entry 'section))
   (h1 ,(entry-ref entry 'title))
   ,(if (string=? (entry-ref entry 'description) "") '() `(p (@ (class "lead")) ,(entry-ref entry 'description)))
   (div (@ (class "prose")) ,@(render-entry entry))
   (nav (@ (class "pager"))
     ,(pager-link (neighbour -1) "prev" "Previous")
     ,(pager-link (neighbour 1) "next" "Next"))
   (style "
.section { margin: 0 0 0.25rem; color: var(--accent); font-weight: 600; font-size: 0.85rem; }
.lead { font-size: 1.15rem; color: var(--muted); margin: 0 0 2rem; }
.pager { display: grid; grid-template-columns: 1fr 1fr; gap: 1rem; margin-top: 4rem; }
.pager a { display: flex; flex-direction: column; padding: 0.9rem 1.1rem; border: 1px solid var(--rule); border-radius: 10px; text-decoration: none; }
.pager a:hover { border-color: var(--accent); }
.pager span { font-size: 0.8rem; color: var(--muted); }
.pager-next { grid-column: 2; text-align: right; }
"))
