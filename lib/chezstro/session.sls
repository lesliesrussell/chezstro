#!chezscheme
;; chezstro-pfu.3
;; Server-side sessions for pages rendered on demand, like Astro.session.
;;
;;   (session-get 'cart [default])   (session-set! 'cart '(1 2))
;;   (session-delete! 'cart)         (session-keys)
;;   (session-regenerate!)           ; new id, same data (do it after login)
;;   (session-destroy!)              ; forget everything, clear the cookie
;;
;; The browser holds only a random 256-bit id in an http-only cookie; the
;; data stays on the server. A session is loaded on first use and saved,
;; with its cookie, only when it changed. Config (all optional):
;;
;;   (session . ((driver . memory)        ; or fs: one file per session
;;               (dir . ".sessions")      ; fs only, relative to the project
;;               (ttl . 86400)            ; seconds; renewed once half has passed
;;               (cookie . "chezstro_session")
;;               (secure . #f)))          ; #t: Secure cookie (HTTPS only)
;;
;; The memory driver forgets everything when the server restarts; fs keeps
;; it, and stores values with write, so they must read back equal.
(library (chezstro session)
  (export current-session make-session-slot session-finish seal-session!   ; chezstro-2tg.8
          session-get session-set! session-delete! session-keys session-id
          session-regenerate! session-destroy!)
  (import (chezscheme) (chezstro util) (chezstro context) (chezstro request))

  ;; ------------------------------------------------------------ settings

  (define (settings)
    (let ([s (config-ref 'session '())])
      (unless (and (list? s) (for-all pair? s))
        (error 'session "the session config must be an alist, e.g. ((driver . fs) (ttl . 3600))" s))
      s))

  (define (opt key default) (alist-ref (settings) key default))

  (define (driver)
    (let ([d (opt 'driver 'memory)])
      (case (if (string? d) (string->symbol d) d)
        [(memory) 'memory]
        [(fs) 'fs]
        [else (error 'session "driver must be memory or fs" d)])))

  (define (ttl)
    (let ([t (opt 'ttl 86400)])
      (unless (and (fixnum? t) (> t 0)) (error 'session "ttl must be a positive number of seconds" t))
      t))

  (define (cookie-name)
    (let ([n (opt 'cookie "chezstro_session")])
      (unless (and (string? n) (> (string-length n) 0)
                   (for-all (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\_ #\-)))) (string->list n)))
        (error 'session "cookie must be a name of letters, digits, _ and -" n))
      n))

  (define (secure?)
    (let ([v (opt 'secure #f)])
      (unless (boolean? v) (error 'session "secure must be #t or #f" v))
      v))

  (define (now) (time-second (current-time)))

  ;; ------------------------------------------------------------ ids

  (define (random-id)
    (let ([bv (call-with-port (open-file-input-port "/dev/urandom")
                (lambda (p) (get-bytevector-n p 32)))])
      (string-downcase (apply string-append (map (lambda (b) (format "~2,'0x" b)) (bytevector->u8-list bv))))))

  ;; Only ids we could have made reach a store (and a file name).
  (define (valid-id? s)
    (and (string? s) (= (string-length s) 64)
         (for-all (lambda (c) (or (char<=? #\0 c #\9) (char<=? #\a c #\f))) (string->list s))))

  ;; ------------------------------------------------------------ stores
  ;; Each holds id -> (expires . alist).

  (define memory (make-hashtable string-hash string=?))
  (define memory-lock (make-mutex))
  (define writes 0)   ; expired entries are swept every 64 saves

  (define (fs-dir)
    (let ([d (opt 'dir ".sessions")])
      (unless (string? d) (error 'session "dir must be a string" d))
      ;; never somewhere the build would publish or the dev server watches
      ;; segments normalised (. and ..), compared case-insensitively
      (let ([segs (fold-left (lambda (acc seg)
                               (cond [(string=? seg ".") acc]
                                     [(string=? seg "..") (if (pair? acc) (cdr acc) acc)]
                                     [else (cons (string-downcase seg) acc)]))
                             '() (path-split-segments d))])
        (when (and (not (string-prefix? "/" d)) (pair? segs) (member (car (reverse segs)) '("public" "src")))
          (error 'session "dir must not be inside public/ or src/" d)))
      (if (string-prefix? "/" d) d (path-join (current-root) d))))

  (define (store-get id)
    (let ([entry (case (driver)
                   [(memory) (with-mutex memory-lock (hashtable-ref memory id #f))]
                   [(fs) (let ([f (path-join (fs-dir) id)])
                           (and (file-regular? f)
                                (guard (c [#t #f]) (call-with-input-file f read))))])])
      (and (pair? entry) (fixnum? (car entry)) (> (car entry) (now)) (list? (cdr entry))
           entry)))   ; (expires . alist)

  (define (store-put! id alist)
    (let ([entry (cons (+ (now) (ttl)) alist)])
      ;; chezstro-pfu.7.1: requests save from many threads
      (when (with-mutex memory-lock (set! writes (+ writes 1)) (= 0 (mod writes 64))) (sweep!))
      (case (driver)
        [(memory) (with-mutex memory-lock (hashtable-set! memory id entry))]
        ;; chezstro-pfu.7.1: a temp name of its own, so two saves of one id can't collide
        [(fs) (let* ([dir (fs-dir)] [f (path-join dir id)] [tmp (string-append f "." (substring (random-id) 0 8) ".tmp")])
                ;; the ids are the file names: only the server's user may list them
                (unless (file-directory? dir) (mkdir-p dir) (chmod dir #o700))
                (guard (c [#t (when (file-exists? tmp) (delete-file tmp)) (raise c)])
                  (call-with-output-file tmp (lambda (p) (write entry p)) 'replace)
                  (chmod tmp #o600)
                  (rename-file tmp f)))])))

  (define (store-delete! id)
    (case (driver)
      [(memory) (with-mutex memory-lock (hashtable-delete! memory id))]
      ;; a failed delete must not pass for a logout: raise
      ;; chezstro-pfu.7.1: already gone (a parallel logout, the sweep) is success
      [(fs) (let ([f (path-join (fs-dir) id)])
              (when (file-regular? f)
                (guard (c [(not (file-exists? f)) (void)])
                  (delete-file f #t))))]))

  (define (sweep!)
    (let ([t (now)])
      (case (driver)
        [(memory) (with-mutex memory-lock
                    (vector-for-each (lambda (id) (unless (> (car (hashtable-ref memory id '(0))) t) (hashtable-delete! memory id)))
                                     (hashtable-keys memory)))]
        [(fs) (let ([dir (fs-dir)])
                (when (file-directory? dir)
                  (for-each (lambda (name)
                              (let ([f (path-join dir name)])
                                (cond
                                  ;; chezstro-pfu.7.1: a temp file is another save in progress
                                  ;; unless it's been there a minute
                                  [(and (string-suffix? ".tmp" name) (valid-id? (substring name 0 (min 64 (string-length name)))))
                                   (when (guard (c [#t #f]) (< (time-second (file-modification-time f)) (- t 60)))
                                     (guard (c [#t #f]) (delete-file f)))]
                                  [(valid-id? name)
                                   (let ([e (guard (c [#t #f]) (call-with-input-file f read))])
                                     (unless (and (pair? e) (fixnum? (car e)) (> (car e) t))
                                       (guard (c [#t #f]) (delete-file f))))])))
                            (directory-list dir))))])))

  ;; ------------------------------------------------------------ per request

  ;; state: unloaded | loaded | destroyed. old: the id the browser sent,
  ;; if the store knew it.
  ;; clear?: a destroyed session's cookie must still be cleared.
  ;; refresh?: an old session more than half expired is saved again.
  (define-record-type slot
    (fields (mutable state) (mutable id) (mutable old) (mutable data) (mutable dirty?)
            (mutable clear?) (mutable refresh?)
            (mutable sealed?)))   ; chezstro-2tg.8: the cookie went out; no more changes

  (define current-session (make-thread-parameter #f))   ; chezstro-pfu.7.1: per thread
  (define (make-session-slot) (make-slot 'unloaded #f #f #f #f #f #f #f))
  ;; chezstro-2tg.8
  (define (seal-session! s) (when s (slot-sealed?-set! s #t)))
  (define (writable-slot who)
    (let ([s (the-slot who)])
      (when (slot-sealed? s)
        (error who "the session cookie was already sent: change the session before returning the stream-response"))
      s))

  (define (the-slot who)
    (let ([s (current-session)])
      (unless s
        (error who "sessions are only available in pages rendered on demand: add (define prerender #f) to the page, or set (output . server)"))
      (when (eq? (slot-state s) 'destroyed)
        (slot-state-set! s 'unloaded)
        (slot-old-set! s #f))
      (when (eq? (slot-state s) 'unloaded)
        (let* ([sent (request-cookie (cookie-name))]
               [entry (and (valid-id? sent) (store-get sent))]
               [alist (and entry (cdr entry))])
          (slot-refresh?-set! s (and entry (< (- (car entry) (now)) (quotient (ttl) 2))))
          (slot-data-set! s (let ([t (make-hashtable equal-hash equal?)])
                              (for-each (lambda (p) (hashtable-set! t (car p) (cdr p))) (or alist '()))
                              t))
          (slot-id-set! s (if alist sent (random-id)))
          (when alist (slot-old-set! s sent))
          (slot-state-set! s 'loaded)))
      s))

  (define session-get
    (case-lambda
      [(key) (session-get key #f)]
      [(key default) (hashtable-ref (slot-data (the-slot 'session-get)) key default)]))

  (define (storable? v)
    (guard (c [#t #f])
      (equal? (read (open-string-input-port (format "~s" v))) v)))

  (define (session-set! key value)
    (let ([s (writable-slot 'session-set!)])
      (when (and (eq? (driver) 'fs) (not (and (storable? key) (storable? value))))
        (error 'session-set! "the fs driver stores values with write; this one would not read back equal" value))
      (hashtable-set! (slot-data s) key value)
      (slot-dirty?-set! s #t)))

  (define (session-delete! key)
    (let ([s (writable-slot 'session-delete!)])
      (when (hashtable-contains? (slot-data s) key)
        (hashtable-delete! (slot-data s) key)
        (slot-dirty?-set! s #t))))

  (define (session-keys)
    (vector->list (hashtable-keys (slot-data (the-slot 'session-keys)))))

  ;; The id, or #f for a session that was never saved.
  (define (session-id)
    (let ([s (the-slot 'session-id)])
      (and (or (slot-old s) (slot-dirty? s)) (slot-id s))))

  ;; A new id for the same data; the old one stops working.
  (define (session-regenerate!)
    (let ([s (writable-slot 'session-regenerate!)])
      (slot-id-set! s (random-id))
      (slot-dirty?-set! s #t)))

  (define (session-destroy!)
    (let ([s (current-session)])
      (unless s (the-slot 'session-destroy!))
      (writable-slot 'session-destroy!)
      (let ([sent (request-cookie (cookie-name))])
        (when (valid-id? sent) (store-delete! sent))
        (when (and (slot-id s) (not (equal? (slot-id s) sent))) (store-delete! (slot-id s)))
        (slot-state-set! s 'destroyed)
        (slot-clear?-set! s (and sent #t))
        (slot-old-set! s #f)
        (slot-id-set! s #f)
        (slot-dirty?-set! s #f))))

  (define (cookie-line value max-age)
    (string-append (cookie-name) "=" value
                   "; Path=" (let ([b (config-ref 'base "/")])
                               (if (and (string? b) (string-prefix? "/" b) (valid-header-value? b) (not (string-index b #\;)))
                                   ;; "/app/" would not match /app
                                   (if (and (> (string-length b) 1) (string-suffix? "/" b)) (substring b 0 (- (string-length b) 1)) b)
                                   "/"))
                   (format "; Max-Age=~a" max-age)
                   "; HttpOnly; SameSite=Lax"
                   (if (secure?) "; Secure" "")))

  ;; Save a changed session and add its cookie to res.
  (define (session-finish res)
    (let ([s (current-session)])
      (cond
        [(not s) res]
        [(and (eq? (slot-state s) 'loaded) (or (slot-dirty? s) (slot-refresh? s)))
         (let-values ([(ks vs) (hashtable-entries (slot-data s))])
           ;; the new id first, so a failed write loses nothing
           (store-put! (slot-id s) (map cons (vector->list ks) (vector->list vs)))
           (when (and (slot-old s) (not (equal? (slot-old s) (slot-id s)))) (store-delete! (slot-old s)))
           (response-with-header res "Set-Cookie" (cookie-line (slot-id s) (ttl))))]
        [(slot-clear? s) (response-with-header res "Set-Cookie" (cookie-line "" 0))]
        [else res])))
  )
