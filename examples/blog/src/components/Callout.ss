;; chezstro-kzs
;; An aside box for .mdx content:  :::(Callout (@ (type "tip"))) ... :::
(define-component (Callout [type "note"] [title #f])
  `(aside (@ (class ,(class-list "callout" type)) (role "note"))
     (strong ,(or title (case type [("tip") "Tip"] [("warning") "Warning"] [else "Note"])))
     (div (slot))
     (style "
       aside { border-left: 4px solid var(--accent); background: var(--code-bg); padding: 0.75rem 1rem;
               border-radius: 0 6px 6px 0; margin: 1.5rem 0; }
       .warning { border-color: #c0392b; }
       .tip { border-color: #4d7a2a; }
       strong { display: block; font-size: 0.85rem; text-transform: uppercase; letter-spacing: 0.05em; }
       div > :first-child { margin-top: 0.25rem; }
       div > :last-child { margin-bottom: 0; }")))
