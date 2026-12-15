;; chezstro-jvb
;; Server-rendered markup for the Counter island; src/islands/Counter.js
;; hydrates it in the browser.
(define-component (Counter [start 0] [label "Clicks"])
  `(div (@ (class "counter"))
     (span ,label)
     (button (@ (type "button") (data-step "-1") (aria-label "decrement")) "−")
     (output ,start)
     (button (@ (type "button") (data-step "1") (aria-label "increment")) "+")
     ;; chezstro-7ua: scoped to this component, hoisted into <head>
     (style "
       .counter { display: inline-flex; align-items: center; gap: 0.6rem; margin: 1rem 0; padding: 0.5rem 0.9rem;
                  border: 1px solid var(--rule); border-radius: 999px; background: #fff; }
       span { color: var(--muted); font-size: 0.9rem; }
       button { width: 2rem; height: 2rem; border-radius: 50%; border: 1px solid var(--rule);
                background: var(--paper); font-size: 1.1rem; cursor: pointer; }
       button:hover { border-color: var(--accent); }
       output { min-width: 2ch; text-align: center; font-weight: 700; font-variant-numeric: tabular-nums; }
       :global(chez-island:not([hydrated])) button { opacity: 0.5; }")))
