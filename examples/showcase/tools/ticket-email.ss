;; chezstro-i45
;; The Container API: render the site's components and pages outside a build,
;; as a mail job on another server would.
;;
;;   chez --libdirs ../../lib --script tools/ticket-email.ss [out.html]
;;
;; (or `just showcase-email` from the chezstro folder)
(import (chezscheme) (chezstro container))

(define site (open-container "."))

;; a component, with props -> HTML
(define email
  (render-component site 'TicketEmail '((name . "Ada") (tier . "Weekend pass") (qty . 2))))

;; a prerendered page -> the HTML the build writes
(define home (render-page-html site "/"))

;; an on-demand endpoint -> a response
(define r (render-page site (container-request "/api/acts/neon-vultures.json")))

(define (contains? s sub)
  (let ([n (string-length s)] [m (string-length sub)])
    (let loop ([i 0])
      (and (<= (+ i m) n) (or (string=? (substring s i (+ i m)) sub) (loop (+ i 1)))))))

(define out (if (pair? (command-line-arguments)) (car (command-line-arguments)) "ticket-email.html"))
(call-with-output-file out (lambda (p) (display email p)) 'replace)
(printf "ticket email: ~a characters, written to ~a\n" (string-length email) out)
(printf "home page: ~a characters, ~a\n" (string-length home)
        (if (contains? home "Headliners") "with the headliners" "MISSING the headliners"))
(printf "/api/acts/neon-vultures.json: ~a ~a\n" (response-status r) (response-body r))
