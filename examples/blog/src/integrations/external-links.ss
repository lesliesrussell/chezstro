;; chezstro-x8u
;; An integration: every Markdown link to another site opens in a new tab
;; and gets an ↗ marker. Hooks receive and return plain SXML.
(define (external? href)
  (or (string-prefix? "http://" href) (string-prefix? "https://" href)))

(define (mark node)
  (cond
    [(and (pair? node) (eq? (car node) 'a)
          (let ([h (sxml-attr node 'href)]) (and (string? h) (external? h))))
     `(a (@ ,@(sxml-attrs node) (target "_blank") (rel "noopener"))
         ,@(map mark (sxml-children node))
         (span (@ (class "ext") (aria-hidden "true")) " ↗"))]
    [(and (pair? node) (symbol? (car node)) (not (memq (car node) '(@ *raw*))))
     (let ([attrs (sxml-attrs node)])
       `(,(car node) ,@(if (null? attrs) '() `((@ ,@attrs))) ,@(map mark (sxml-children node))))]
    [else node]))

(integration "external-links"
  'transform-markdown (lambda (nodes) (map mark nodes)))
