;; chezstro-pfu.1
;; Middleware runs around every page and endpoint: per request for pages
;; rendered on demand, once per page at build time for prerendered ones.
;; (next) renders the page and returns its response; return that (changed
;; or not), or answer yourself with (response ...) or (redirect ...).

;; Values put in locals are visible to the page with (local-ref 'key).
(define (visitor next)
  (local-set! 'visitor (and (on-demand?) (request-cookie "name")))
  (next))

;; Headers added to every response after the page renders.
(define (security-headers next)
  (let ([res (next)])
    (response-with-header
      (response-with-header res "X-Content-Type-Options" "nosniff")
      "Referrer-Policy" "strict-origin-when-cross-origin")))

;; How long the page took, visible in the browser's network panel.
(define (timing next)
  (let* ([start (real-time)] [res (next)])
    (response-with-header res "Server-Timing" (format "render;dur=~a" (- (real-time) start)))))

(define on-request (sequence security-headers timing visitor))
