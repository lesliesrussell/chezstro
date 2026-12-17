;; chezstro-88b.5
;; Let fate pick: a Scheme island. The server renders the first act; in the
;; browser chez-wasm runs this same file, and each spin renders the card
;; with the same procedure the server used.

(define (card act)
  `(a (@ (href ,(prop act 'href))
         (class "group block rounded-2xl border border-white/10 bg-night p-5 hover:border-hot"))
     (span (@ (class "chip")) ,(prop act 'genre))
     (h3 (@ (class "display mt-2 text-3xl md:text-4xl")) ,(prop act 'name))
     (p (@ (class "mt-1 text-sm capitalize text-white/65"))
        ,(format "~a · ~a" (prop act 'day) (prop act 'stage)))))

(define (render props)
  (let ([acts (prop props 'acts '())])
    `(div (@ (class "flex flex-col gap-4 md:flex-row md:items-center"))
       (div (@ (class "fate-card min-w-0 flex-1") (aria-live "polite"))
         ,(if (null? acts) '(p "Nobody's playing yet.") (card (car acts))))
       ;; it can only spin with JavaScript: mount shows it
       (button (@ (type "button") (hidden #t)
                  (class "rounded-full bg-lime px-6 py-3 font-bold uppercase tracking-wider text-ink hover:bg-white"))
         "Spin again"))))

(define (mount root props)
  (let* ([acts (list->vector (prop props 'acts '()))]
         [n (vector-length acts)]
         [shown 0]
         [slot (dom-query root ".fate-card")]
         [button (dom-query root "button")])
    (when (> n 1)
      ;; a seed of its own, or every visitor would spin the same acts
      (let ([now (current-time)])
        (random-seed (+ 1 (modulo (+ (* 1000 (time-second now)) (quotient (time-nanosecond now) 1000000)) 4294967086))))
      (dom-attr! button "hidden" #f)
      (dom-on button "click"
        (lambda (event)
          ;; any act but the one showing
          (set! shown (modulo (+ shown 1 (random (- n 1))) n))
          (dom-render! slot (card (vector-ref acts shown))))))))
