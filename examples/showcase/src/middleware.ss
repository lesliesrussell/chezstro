;; chezstro-i45
;; Runs around every page: per request for on-demand ones, once per page at
;; build time for prerendered ones (where there is no request).

;; a header on everything the server renders
(define (loud next)
  (let ([r (next)])
    (if (on-demand?)
        (response-with-header (response-with-header r "X-Slambang" "turn it up") "X-Frame-Options" "DENY")
        r)))

;; /backstage/ is for the crew: no session, no entry (the login page is open)
(define (crew-only next)
  (let ([path (if (on-demand?) (request-path) "")])
    (if (and (on-demand?)
             (string-prefix? (href "/backstage/") path)
             (not (string-prefix? (href "/backstage/login/") path))
             (not (session-get 'crew #f)))
        (redirect (string-append (href "/backstage/login/") "?next=" (url-encode path)))
        (begin
          (local-set! 'crew (and (on-demand?) (session-get 'crew #f)))
          (next)))))

;; /surprise/ shows a random act's page under its own URL: a rewrite
(define (surprise next)
  (if (and (on-demand?) (string=? (request-path) (href "/surprise/")))
      (let ([acts (get-collection "artists")])
        (next (href (string-append "/lineup/" (entry-slug (list-ref acts (random (length acts)))) "/"))))
      (next)))

(define on-request (sequence loud crew-only surprise))
