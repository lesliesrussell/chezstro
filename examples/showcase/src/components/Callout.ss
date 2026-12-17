;; chezstro-i45
;; A boxed note, used from MDX (:::(Callout ...)) and Markdoc ({% callout %}).
(define-component (Callout [type "note"])
  `(aside (@ (class ,(string-append "callout callout-" type)) (role "note"))
     (strong (@ (class "label")) ,(cond [(equal? type "tip") "Pro tip"] [(equal? type "warning") "Heads up"] [else "Note"]))
     (div (slot))
     (style "
       .callout { border-radius: 1rem; padding: 1rem 1.2rem; margin: 1.5rem 0; border: 2px solid var(--color-ice); background: #2ee6ff12; }
       .callout-tip { border-color: var(--color-lime); background: #c4ff2e12; }
       .callout-warning { border-color: var(--color-hot); background: #ff2e9712; }
       .label { display: block; font-family: var(--font-display); text-transform: uppercase; font-size: 1.1rem; letter-spacing: .03em; }
       .callout-tip .label { color: var(--color-lime); } .callout-warning .label { color: var(--color-hot); }
       p { margin: .3rem 0 0; }
     ")))
