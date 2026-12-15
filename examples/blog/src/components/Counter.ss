;; chezstro-jvb
;; Server-rendered markup for the Counter island; src/islands/Counter.js
;; hydrates it in the browser.
(define-component (Counter [start 0] [label "Clicks"])
  `(div (@ (class "counter"))
     (span ,label)
     (button (@ (type "button") (data-step "-1") (aria-label "decrement")) "−")
     (output ,start)
     (button (@ (type "button") (data-step "1") (aria-label "increment")) "+")))
