;; chezstro-i45
;; On demand, for any id, without get-static-paths: 404s are real 404s.
(define prerender #f)
(define act (get-entry "artists" (param 'id)))
(set-header! "Cache-Control" "public, max-age=60")
(if act
    (response (json->string `((id . ,(entry-id act)) (name . ,(entry-ref act 'name)) (method . ,(request-method))
                              (asked-at . ,(time-second (current-time)))))
              200 '(("Content-Type" . "application/json")))
    (response (json->string `((error . ,(string-append "no act called " (param 'id)))))
              404 '(("Content-Type" . "application/json"))))
