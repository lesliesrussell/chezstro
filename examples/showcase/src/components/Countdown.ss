;; chezstro-i45
;; The server's half of the Countdown island: the numbers as of the build (or
;; the request). src/islands/Countdown.ts takes over in the browser and ticks.

;; "2027-07-16T14:00:00+02:00", "...Z" or "...00.5Z" -> seconds since the epoch
(define (iso->seconds s)
  (let* ([n (lambda (a b) (string->number (substring s a b)))]
         ;; the zone, after any fraction of a second
         [z (let skip ([i 19]) (if (and (< i (string-length s)) (memv (string-ref s i) '(#\. #\0 #\1 #\2 #\3 #\4 #\5 #\6 #\7 #\8 #\9))) (skip (+ i 1)) i))]
         [zone (string-ref s z)]
         [offset (if (char=? zone #\Z)
                     0
                     (* (if (char=? zone #\-) -1 1) (+ (* 3600 (n (+ z 1) (+ z 3))) (* 60 (n (+ z 4) (+ z 6))))))])
    (time-second
      (date->time-utc
        (make-date 0 (n 17 19) (n 14 16) (n 11 13) (n 8 10) (n 5 7) (n 0 4) offset)))))

(define-component (Countdown target [label "until the gates open"])
  (let* ([left (max 0 (- (iso->seconds target) (time-second (current-time))))]
         [units `(("days" . ,(quotient left 86400))
                  ("hours" . ,(quotient (modulo left 86400) 3600))
                  ("min" . ,(quotient (modulo left 3600) 60))
                  ("sec" . ,(modulo left 60)))])
    `(div (@ (class "countdown"))
       (dl (@ (class "flex gap-3 md:gap-5"))
         ,@(map (lambda (u)
                  `(div (@ (class "unit"))
                     (dt ,(car u))
                     (dd (@ (data-unit ,(car u))) ,(number->string (cdr u)))))
                units))
       (p (@ (class "mt-2 text-sm uppercase tracking-widest text-white/70")) ,label)
       (style "
         .unit { min-width: 4.5rem; padding: .6rem .8rem; border-radius: 1rem; background: #0c0618cc; border: 1px solid #ffffff22; text-align: center; display: flex; flex-direction: column-reverse; }
         dd { font-family: var(--font-display); font-size: clamp(2rem, 6vw, 3.5rem); line-height: 1; font-variant-numeric: tabular-nums; }
         dt { font-size: .7rem; text-transform: uppercase; letter-spacing: .15em; color: var(--color-lime); }
       "))))
