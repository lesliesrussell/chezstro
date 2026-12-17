;; chezstro-i45
;; Server functions with checked input, called from forms and from islands.

;; shared between requests (each runs on its own thread): guard with a mutex
(define tally-lock (make-mutex))
(define cheers 0)
(define encore-songs '("Return Undefined" "Hygiene (Extended)" "Unquote-Splicing" "The Long Tail Call"))
(define votes (map (lambda (s) (cons s 0)) encore-songs))

(define-action 'buy-tickets
  '((tier (one-of "day" "weekend" "backstage"))
    (qty integer (min . 1) (max . 8))
    (name string (min . 2) (max . 60)))
  (lambda (input)
    (let* ([tier (alist-ref input 'tier)]
           [qty (alist-ref input 'qty)]
           [cart (session-get 'cart '())]
           [held (fold-left (lambda (n l) (+ n (alist-ref l 'qty 0))) 0 cart)])
      (when (> (+ held qty) 8)
        (action-error 'conflict (format "Eight tickets per visitor, and you have ~a already" held)))
      (when (and (string=? tier "backstage") (> qty 2))
        (action-error 'unprocessable-content "Backstage bundles are two per visitor" '((qty . "two at most"))))
      (session-set! 'cart (append cart (list `((tier . ,tier) (qty . ,qty)))))
      (session-set! 'name (alist-ref input 'name))
      `((tier . ,tier) (qty . ,qty)))))

(define-action 'clear-cart #f
  (lambda (input) (session-delete! 'cart) '((cleared . #t))))

(define-action 'cheer
  '((loudness integer (min . 1) (max . 10) (default . 1) optional))
  (lambda (input)
    (with-mutex tally-lock
      (set! cheers (+ cheers (alist-ref input 'loudness)))
      `((total . ,cheers)))))

(define-action 'vote
  `((song (one-of ,@encore-songs)))
  (lambda (input)
    (with-mutex tally-lock
      (let ([pair (assoc (alist-ref input 'song) votes)])
        (set-cdr! pair (+ (cdr pair) 1))
        `((tallies . ,(map (lambda (v) (cons (string->symbol (car v)) (cdr v))) votes)))))))

;; compares every character, so the time taken doesn't say how much matched
(define (same-secret? a b)
  (let ([n (max (string-length a) (string-length b))])
    (let loop ([i 0] [diff (if (= (string-length a) (string-length b)) 0 1)])
      (if (= i n)
          (= diff 0)
          (loop (+ i 1)
                (fxlogor diff (fxlogxor (if (< i (string-length a)) (char->integer (string-ref a i)) 0)
                                        (if (< i (string-length b)) (char->integer (string-ref b i)) 0))))))))

(define-action 'login
  '((password string (min . 1)))
  (lambda (input)
    (unless (same-secret? (alist-ref input 'password) (env-get 'BACKSTAGE_PASSWORD))
      (action-error 'unauthorized "That's not the password" '((password . "wrong"))))
    (session-regenerate!)          ; a fresh id at login, so a planted one is useless
    (session-set! 'crew "crew")
    '((ok . #t))))

(define-action 'logout #f
  (lambda (input) (session-destroy!) '((ok . #t))))
