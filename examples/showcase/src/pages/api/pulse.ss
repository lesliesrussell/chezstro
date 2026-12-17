;; chezstro-i45
;; Server-sent events, streamed: a crowd-energy reading every second for half
;; a minute (EventSource reconnects by itself afterwards).
(define prerender #f)
(define stages '("main" "tent" "dome"))
(stream-response
  (lambda (send)
    (send "retry: 2000\n\n")
    (let loop ([i 0])
      (when (< i 30)
        (for-each (lambda (s)
                    (send (format "event: energy\ndata: {\"stage\":\"~a\",\"energy\":~a}\n\n" s (+ 30 (random 71)))))
                  stages)
        (sleep (make-time 'time-duration 0 1))
        (loop (+ i 1)))))
  200 '(("Content-Type" . "text/event-stream") ("Cache-Control" . "no-cache") ("X-Accel-Buffering" . "no")))
