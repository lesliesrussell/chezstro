#!chezscheme
;; chezstro-jvb
;; A small single-threaded HTTP/1.1 server over the libc socket API (via the
;; FFI). `chezstro dev` serves the output directory, rebuilds when anything
;; under src/, public/ or the config changes, shows build errors in the
;; browser, and reloads open pages. `chezstro preview` serves a finished build.
(library (chezstro server)
  (export serve-dev serve-preview mime-type decode-url-path resolve-request-path
          parse-size http-date static-cache-control  ; chezstro-r4d.4
          serve-standalone listen-address ip-literal?  ; chezstro-r4d.6
          browse-url  ; chezstro-r4d.7
          css-only-change?  ; chezstro-2tg.2
          islands-only-change?  ; chezstro-ui2.4
          foreground-terminal? controlling-terminal?  ; chezstro-r4d.8, chezstro-e11
          parse-ipv6 host-for-url  ; chezstro-c8s
          dev-middleware  ; chezstro-x8u
          on-demand-fallback  ; chezstro-cgd
          rewrite-matcher  ; chezstro-pfu.1
          read-request-head  ; chezstro-pfu.7.2
          accepts-gzip? compressible-type? gzip-negotiate  ; chezstro-pfu.7.3
          send-stream client-http11?  ; chezstro-2tg.8
          toolbar-module  ; chezstro-ui2.9
          canonical-page-path  ; chezstro-a7o
          encode-decoded-path  ; chezstro-b7m
          serve-request  ; chezstro-m3c: for tests
          dev-out-dir  ; chezstro-dkj
          fresh-random-seed  ; chezstro-n6c
          bad-request-target? method-token?)  ; chezstro-u94
  (import (chezscheme) (chezstro util) (chezstro html) (chezstro build) (chezstro context) (chezstro runtime)
          (chezstro redirects) (chezstro integrations)
          (chezstro request) (chezstro router)
          (chezstro gzip)  ; chezstro-pfu.7.3
          (only (chezstro i18n) i18n-fallback-path)  ; chezstro-cgd
          (chezstro env)  ; chezstro-pfu.5
          (only (chezstro content) loader-watch-paths loader-walk)  ; chezstro-pfu.6
          (only (chezstro server-islands) valid-island-name? islands-key-file islands-key-mismatch))  ; chezstro-pfu.4, chezstro-2tg.9

  ;; ------------------------------------------------------------ libc

  (define macos? (and (string-contains (symbol->string (machine-type)) "osx") #t))

  (define libc-loaded
    (begin
      (guard (c [#t (void)])
        (load-shared-object (if macos? "libc.dylib" "libc.so.6")))
      #t))

  (define c-socket (foreign-procedure "socket" (int int int) int))
  (define c-setsockopt (foreign-procedure "setsockopt" (int int int u8* int) int))
  (define c-bind (foreign-procedure "bind" (int u8* int) int))
  (define c-listen (foreign-procedure "listen" (int int) int))
  ;; chezstro-8y4: calls that block are __collect_safe, so a thread waiting
  ;; in accept/recv/send does not stop the others from collecting. Their
  ;; buffers are locked so the collector cannot move them meanwhile.
  (define c-accept (foreign-procedure __collect_safe "accept" (int uptr uptr) int))
  (define c-recv* (foreign-procedure __collect_safe "recv" (int u8* size_t int) ssize_t))
  (define c-send* (foreign-procedure __collect_safe "send" (int u8* size_t int) ssize_t))
  (define (with-locked bv thunk)
    (lock-object bv)
    (dynamic-wind void thunk (lambda () (unlock-object bv))))
  (define (c-recv fd bv n flags) (with-locked bv (lambda () (c-recv* fd bv n flags))))
  ;; chezstro-r4d.7: the dev hotkey thread waits on the terminal
  (define c-read* (foreign-procedure __collect_safe "read" (int u8* size_t) ssize_t))
  (define (c-send fd bv n flags) (with-locked bv (lambda () (c-send* fd bv n flags))))
  (define c-close (foreign-procedure "close" (int) int))
  (define c-shutdown (foreign-procedure "shutdown" (int int) int))   ; chezstro-pfu.7.2
  (define c-signal (foreign-procedure "signal" (int uptr) uptr))

  (define AF_INET 2)
  (define SOCK_STREAM 1)
  (define SOL_SOCKET (if macos? #xffff 1))
  (define SO_REUSEADDR (if macos? 4 2))
  (define SO_RCVTIMEO (if macos? #x1006 20))
  (define SO_SNDTIMEO (if macos? #x1005 21))   ; chezstro-hxn
  (define SIGPIPE 13)
  ;; chezstro-r4d.8: dev hotkeys
  (define SIGTTIN 21)   ; same on macOS and Linux
  (define c-exit (foreign-procedure "exit" (int) void))   ; ends the process from any thread
  (define c-getpgrp (foreign-procedure "getpgrp" () int))
  (define c-tcgetpgrp (foreign-procedure "tcgetpgrp" (int) int))
  ;; stdin is a terminal and this process is its foreground job (a background
  ;; job reading the terminal would be stopped by SIGTTIN)
  (define (foreground-terminal?)
    (let ([fg (c-tcgetpgrp 0)]) (and (> fg 0) (= fg (c-getpgrp)))))
  ;; chezstro-e11: stdin is this process's controlling terminal, in front or
  ;; not (after setsid, or for another tty, it never can be)
  (define (controlling-terminal?) (> (c-tcgetpgrp 0) 0))
  (define SIG_IGN 1)

  (define (sockaddr-in host port)
    (let ([bv (make-bytevector 16 0)]
          [octets (map string->number (string-split host #\.))])
      (unless (and (= (length octets) 4) (for-all (lambda (o) (and o (<= 0 o 255))) octets))
        (error 'serve "host must be an IPv4 or IPv6 address (e.g. 127.0.0.1, ::1)" host))
      (if macos?
          (begin (bytevector-u8-set! bv 0 16) (bytevector-u8-set! bv 1 AF_INET))
          (bytevector-u16-set! bv 0 AF_INET (endianness little)))
      (bytevector-u16-set! bv 2 port (endianness big))
      (for-each (lambda (i o) (bytevector-u8-set! bv (+ 4 i) o)) '(0 1 2 3) octets)
      bv))

  ;; chezstro-c8s: IPv6
  (define AF_INET6 (if macos? 30 10))

  (define (strip-brackets host)
    (if (and (string-prefix? "[" host) (string-suffix? "]" host))
        (substring host 1 (- (string-length host) 1))
        host))

  (define (ipv6-host? host) (and (string-index host #\:) #t))

  ;; "2001:db8::1" -> 16-byte bytevector, or #f. Accepts :: compression and a
  ;; trailing dotted IPv4 part ("::ffff:127.0.0.1"); no zone ids.
  (define (parse-ipv6 text)
    (let ([text (strip-brackets text)])
      (define (hex-group s)
        (and (<= 1 (string-length s) 4)
             (for-all (lambda (c) (or (char-numeric? c) (memv (char-downcase c) '(#\a #\b #\c #\d #\e #\f)))) (string->list s))
             (string->number s 16)))
      (define (groups part)
        ;; -> list of 16-bit values or #f
        (if (string=? part "")
            '()
            (let loop ([fields (string-split part #\:)] [acc '()])
              (cond
                [(null? fields) (reverse acc)]
                [(and (null? (cdr fields)) (string-index (car fields) #\.))
                 (let ([o (map string->number (string-split (car fields) #\.))])
                   (and (= (length o) 4) (for-all (lambda (x) (and x (exact? x) (<= 0 x 255))) o)
                        (loop '() (cons (+ (* 256 (caddr o)) (cadddr o)) (cons (+ (* 256 (car o)) (cadr o)) acc)))))]
                [(hex-group (car fields)) => (lambda (v) (loop (cdr fields) (cons v acc)))]
                [else #f]))))
      (let* ([dc (string-contains text "::")]
             [vals (if dc
                       (and (not (string-contains (substring text (+ dc 1) (string-length text)) "::"))
                            (let ([l (groups (substring text 0 dc))] [r (groups (substring text (+ dc 2) (string-length text)))])
                              (and l r (< (+ (length l) (length r)) 8)
                                   (append l (make-list (- 8 (length l) (length r)) 0) r))))
                       (groups text))])
        (and vals (= (length vals) 8)
             (let ([bv (make-bytevector 16 0)])
               (for-each (lambda (i v) (bytevector-u16-set! bv (* 2 i) v (endianness big))) (iota 8) vals)
               bv)))))

  (define (sockaddr-in6 host port)
    (let ([addr (or (parse-ipv6 host) (error 'serve "invalid IPv6 address" host))]
          [bv (make-bytevector 28 0)])
      (if macos?
          (begin (bytevector-u8-set! bv 0 28) (bytevector-u8-set! bv 1 AF_INET6))
          (bytevector-u16-set! bv 0 AF_INET6 (endianness little)))
      (bytevector-u16-set! bv 2 port (endianness big))
      (bytevector-copy! addr 0 bv 8 16)
      bv))

  ;; For printing URLs: IPv6 literals need brackets.
  (define (host-for-url host)
    (let ([h (strip-brackets host)]) (if (ipv6-host? h) (string-append "[" h "]") h)))

  (define (int-bytes n)
    (let ([bv (make-bytevector 4 0)]) (bytevector-s32-native-set! bv 0 n) bv))

  (define (timeval-ms-bytes ms)   ; chezstro-pfu.7.2
    (let ([bv (make-bytevector 16 0)])
      (bytevector-s64-native-set! bv 0 (quotient ms 1000))
      (bytevector-s32-native-set! bv 8 (* 1000 (remainder ms 1000)))
      bv))

  (define (timeval-bytes seconds)
    (let ([bv (make-bytevector 16 0)]) (bytevector-s64-native-set! bv 0 seconds) bv))

  ;; Returns (values fd port), trying successive ports if one is taken.
  (define (open-listener host port)
    (c-signal SIGPIPE SIG_IGN)
    (let loop ([port port] [tries 0])
      (let* ([v6? (ipv6-host? host)]   ; chezstro-c8s
             [fd (c-socket (if v6? AF_INET6 AF_INET) SOCK_STREAM 0)])
        (when (< fd 0) (error 'serve "socket() failed"))
        (c-setsockopt fd SOL_SOCKET SO_REUSEADDR (int-bytes 1) 4)
        (cond
          [(and (= 0 (if v6? (c-bind fd (sockaddr-in6 host port) 28) (c-bind fd (sockaddr-in host port) 16)))
                (= 0 (c-listen fd 64)))
           (values fd port)]
          [(< tries 20)
           (c-close fd)
           (printf "  port ~a is in use, trying ~a\n" port (+ port 1))
           (loop (+ port 1) (+ tries 1))]
          [else (error 'serve "could not bind a port" host port)]))))

  ;; chezstro-hxn: each send waits at most SO_SNDTIMEO (set per connection),
  ;; and a whole response at most send-deadline-ms, so a client that stops
  ;; reading only costs its own thread.
  (define send-deadline-ms 30000)
  ;; chezstro-pfu.7.2: a send that doesn't finish marks the connection
  ;; broken, so no further response follows a truncated one.
  (define send-failed (make-thread-parameter #f))   ; a box per connection, or #f
  (define (send-all fd bv)
    (let loop ([off 0] [deadline (+ (real-time) send-deadline-ms)])
      (cond
        [(>= off (bytevector-length bv)) #t]
        [(>= (real-time) deadline) (let ([b (send-failed)]) (when b (set-box! b #t))) #f]
        [else
         (let* ([chunk (if (= off 0) bv
                           (let ([c (make-bytevector (- (bytevector-length bv) off))])
                             (bytevector-copy! bv off c 0 (bytevector-length c))
                             c))]
                [n (c-send fd chunk (bytevector-length chunk) 0)])
           (if (> n 0)
               (loop (+ off n) deadline)
               (begin (let ([b (send-failed)]) (when b (set-box! b #t))) #f)))])))

  ;; Read the request head (up to the blank line). #f on timeout/close or if
  ;; the client takes longer than the per-connection deadline overall.
  (define request-deadline-ms 2000)
  ;; chezstro-pfu.7.2: keep-alive
  (define idle-ms 5000)             ; an open connection waits this long for the next request
  (define max-requests 100)         ; then closes, so no client holds a thread forever
  (define keep-alive? (make-thread-parameter #f))
  (define client-http11? (make-thread-parameter #t))   ; chezstro-2tg.8: HTTP/1.0 has no chunked bodies
  (define (connection-header) (if (keep-alive?) "Connection: keep-alive\r\nKeep-Alive: timeout=4\r\n" "Connection: close\r\n"))   ; below idle-ms, so a client never races the close
  (define max-head-bytes 16384)

  ;; Has the blank line ending the head arrived? (CRLFCRLF, or LFLF from
  ;; bare-LF clients.)
  (define (head-complete? chunks)
    (let* ([bv (apply bytevector-append* (reverse chunks))] [n (bytevector-length bv)])
      (define (at i b) (and (< i n) (= (bytevector-u8-ref bv i) b)))
      (let loop ([i 0])
        (cond [(>= i n) #f]
              [(and (at i 13) (at (+ i 1) 10) (at (+ i 2) 13) (at (+ i 3) 10)) #t]
              [(and (at i 10) (at (+ i 1) 10)) #t]
              [else (loop (+ i 1))]))))

  (define (bytevector-append* . bvs)
    (let ([out (make-bytevector (apply + (map bytevector-length bvs)))])
      (let loop ([bvs bvs] [off 0])
        (if (null? bvs) out
            (begin (bytevector-copy! (car bvs) 0 out off (bytevector-length (car bvs)))
                   (loop (cdr bvs) (+ off (bytevector-length (car bvs)))))))))

  ;; chezstro-px0
  ;; -> (head-string . body-bytevector), 'too-large, or #f (timeout/closed).
  ;; The body is read up to Content-Length (at most max-body-bytes).
  (define max-body-bytes (* 1024 1024))

  ;; chezstro-r4d.4
  ;; (max-body . n) in the config: bytes, or a string such as "512K", "10M", "1G".
  (define (parse-size v)
    (define (bad) (error 'chezstro (format "max-body must be a byte count or a string like \"10M\", not ~s" v)))
    (cond
      [(and (integer? v) (exact? v) (> v 0)) v]
      [(string? v)
       (let* ([t (string-trim v)]
              [n (string-length t)]
              [unit (and (> n 0) (char-upcase (string-ref t (- n 1))))]
              [mult (case unit [(#\K) 1024] [(#\M) (* 1024 1024)] [(#\G) (* 1024 1024 1024)] [else #f])]
              [num (string->number (if mult (substring t 0 (- n 1)) t))])
         (if (and num (exact? num) (integer? num) (> num 0)) (* num (or mult 1)) (bad)))]
      [else (bad)]))

  (define (configure-body-limit! config)
    (set! max-body-bytes (parse-size (alist-ref config 'max-body (* 1024 1024)))))

  ;; Production caching (preview/serve): hashed images under _assets/ are
  ;; immutable; everything else revalidates with ETag / Last-Modified.
  (define cache-static? #f)

  (define (static-cache-control base path)
    ;; chezstro-r4d.9: _assets/ holds only chezstro's hashed images, fonts and stylesheets (the build
    ;; refuses a public/_assets/), so the whole directory is immutable
    (if (string-prefix? (string-append (if (string=? base "/") "" (string-trim-right* base)) "/_assets/") path)
        "public, max-age=31536000, immutable"
        "public, max-age=0, must-revalidate"))

  (define (http-date secs)
    (let ([d (time-utc->date (make-time 'time-utc 0 secs) 0)])
      (format "~a, ~2,'0d ~a ~d ~2,'0d:~2,'0d:~2,'0d GMT"
              (vector-ref '#("Sun" "Mon" "Tue" "Wed" "Thu" "Fri" "Sat") (date-week-day d))
              (date-day d)
              (vector-ref '#("Jan" "Feb" "Mar" "Apr" "May" "Jun" "Jul" "Aug" "Sep" "Oct" "Nov" "Dec") (- (date-month d) 1))
              (date-year d) (date-hour d) (date-minute d) (date-second d))))

  (define (head-end bv)
    ;; -> index where the body starts, or #f
    (let ([n (bytevector-length bv)])
      (define (at i b) (and (< i n) (= (bytevector-u8-ref bv i) b)))
      (let loop ([i 0])
        (cond [(>= i n) #f]
              [(and (at i 13) (at (+ i 1) 10) (at (+ i 2) 13) (at (+ i 3) 10)) (+ i 4)]
              [(and (at i 10) (at (+ i 1) 10)) (+ i 2)]
              [(and (at i 10) (at (+ i 1) 13) (at (+ i 2) 10)) (+ i 3)]   ; chezstro-pfu.7.2
              [else (loop (+ i 1))]))))

  ;; chezstro-pfu.7.2
  ;; -> the body length, #f without one, or 'bad. Strict, because a
  ;; connection is reused: digits only, every copy the same, and no space
  ;; before a header's colon (a proxy might read any of those differently,
  ;; and the leftover body would be taken for the next request).
  (define (content-length head)
    (let loop ([lines (cdr (string-split (string-replace-all head "\r" "") #\newline))] [found #f])
      (if (null? lines)
          found
          (let* ([l (car lines)] [c (string-index l #\:)])
            (cond
              [(or (string=? l "") (not c)) (loop (cdr lines) found)]
              [(let ([name (substring l 0 c)])
                 (or (string=? name "") (exists char-whitespace? (string->list name))))
               'bad]
              [(string-ci=? (substring l 0 c) "content-length")
               (let ([v (string-trim (substring l (+ c 1) (string-length l)))])
                 (if (and (> (string-length v) 0) (<= (string-length v) 15)
                          (for-all char-numeric? (string->list v))
                          (for-all (lambda (ch) (char<=? #\0 ch #\9)) (string->list v)))
                     (let ([n (string->number v 10)])
                       (if (and found (not (= found n))) 'bad (loop (cdr lines) n)))
                     'bad))]
              [else (loop (cdr lines) found)])))))

  ;; chezstro-pfu.7.2
  ;; Read one request from fd, starting with pending (bytes already read
  ;; past the previous request). wait-ms: how long the head may take.
  ;; -> (values result leftover), result being (head . body), 'too-large,
  ;; 'timeout, 'chunked, or #f (closed, garbage, or too slow).
  (define (read-request-head fd pending wait-ms)
    (let ([buf (make-bytevector 4096)] [deadline (+ (real-time) wait-ms)])
      (define (recv)   ; -> bytevector, 'retry (timeout), or #f (closed)
        (let ([n (c-recv fd buf 4096 0)])
          (cond [(> n 0) (let ([b (make-bytevector n)]) (bytevector-copy! buf 0 b 0 n) b)]
                [(= n 0) #f]
                [else 'retry])))
      (let loop ([bv pending])
        (let* ([bv (let skip ([i 0])   ; chezstro-pfu.7.2: blank lines before a request are ignored
                     (if (and (< i (bytevector-length bv)) (memv (bytevector-u8-ref bv i) '(13 10)))
                         (skip (+ i 1))
                         (if (= i 0) bv (bytevector-slice bv i (bytevector-length bv)))))]
               [end (head-end bv)])
          (cond
            [end
             (let* ([head (utf8->string (bytevector-slice bv 0 end))]
                    [cl (content-length head)]
                    [len (if (fixnum? cl) cl 0)])
               (cond
                 [(eq? cl 'bad) (values 'bad #vu8())]   ; chezstro-pfu.7.2
                 [(> len max-body-bytes) (values 'too-large #vu8())]
                 ;; chezstro-hxn: the body would otherwise be silently dropped
                 [(exists (lambda (h) (string=? (car h) "transfer-encoding")) (parse-headers head)) (values 'chunked #vu8())]
                 [else
                   ;; chezstro-3kh: the body gets its own deadline, scaled to its
                   ;; size (2 s + 1 s per 64 KiB); recv timeouts retry until then
                   (let ([body-deadline (+ (real-time) request-deadline-ms (quotient (* 1000 len) 65536))])
                     (let body-loop ([parts (list (bytevector-slice bv end (bytevector-length bv)))]
                                     [have (- (bytevector-length bv) end)])
                       (cond
                         [(>= have len)
                          (let ([all (apply bytevector-append* (reverse parts))])
                            (values (cons head (bytevector-slice all 0 len))
                                    (bytevector-slice all len (bytevector-length all))))]
                         [(> (real-time) body-deadline) (values 'timeout #vu8())]
                         [else
                          (let ([b (recv)])
                            (cond [(bytevector? b) (body-loop (cons b parts) (+ have (bytevector-length b)))]
                                  [(not b) (values #f #vu8())]   ; client closed
                                  [else (body-loop parts have)]))])))]))]
            [(or (> (bytevector-length bv) max-head-bytes) (> (real-time) deadline)) (values #f #vu8())]
            [else
             (let ([b (recv)])
               (cond [(bytevector? b) (loop (bytevector-append* bv b))]
                     [(not b) (values #f #vu8())]
                     [else (loop bv)]))])))))

  (define (bytevector-slice bv start end)
    (let ([out (make-bytevector (- end start))])
      (bytevector-copy! bv start out 0 (- end start))
      out))

  (define (parse-headers head)
    (filter (lambda (x) x)
            (map (lambda (l)
                   (let ([c (string-index l #\:)])
                     (and c (cons (string-downcase (string-trim (substring l 0 c)))
                                  (string-trim (substring l (+ c 1) (string-length l)))))))
                 (cdr (string-split (string-replace-all head "\r" "") #\newline)))))

  ;; ------------------------------------------------------------ HTTP

  ;; chezstro-pfu.1: mime-type lives in util (the renderer needs it too)

  (define (hex-digit c)
    (cond [(char<=? #\0 c #\9) (- (char->integer c) 48)]
          [(char<=? #\a (char-downcase c) #\f) (- (char->integer (char-downcase c)) 87)]
          [else #f]))

  ;; Percent-decode a URL path (UTF-8 aware); strips query and fragment.
  (define (decode-url-path raw)
    (let* ([cut (let ([q (string-index raw #\?)] [h (string-index raw #\#)])
                  (cond [(and q h) (min q h)] [else (or q h)]))]
           [s (if cut (substring raw 0 cut) raw)]
           [n (string-length s)])
      (let loop ([i 0] [bytes '()])
        (cond
          [(>= i n) (utf8->string (u8-list->bytevector (reverse bytes)))]
          [(and (char=? (string-ref s i) #\%) (< (+ i 2) n)
                (hex-digit (string-ref s (+ i 1))) (hex-digit (string-ref s (+ i 2))))
           (loop (+ i 3) (cons (+ (* 16 (hex-digit (string-ref s (+ i 1)))) (hex-digit (string-ref s (+ i 2)))) bytes))]
          [else (loop (+ i 1) (append (reverse (bytevector->u8-list (string->utf8 (string (string-ref s i))))) bytes))]))))

  ;; Map a decoded URL path to a file under out-dir.
  ;; -> (file . path) | (redirect . location) | (not-found . #f)
  (define (resolve-request-path out-dir path base)
    (if (exists (lambda (c) (or (char<? c #\space) (char=? c #\delete))) (string->list path))
        '(not-found . #f)   ; NUL/CR/LF would reach libc or response headers
        (resolve-clean-path out-dir path base)))

  (define (under-base? base path)
    (let ([b (string-trim-right* base)])
      (or (string=? path b) (string-prefix? (string-append b "/") path))))

  (define (resolve-clean-path out-dir path base)
    (let* ([path (if (and (not (string=? base "/")) (under-base? base path))
                     (let ([rest (substring path (string-length (string-trim-right* base)) (string-length path))])
                       (if (string=? rest "") "/" rest))
                     path)]
           [segs (path-split-segments path)])
      (cond
        [(exists (lambda (s) (member s '(".." "."))) segs) '(not-found . #f)]
        ;; chezstro-r4d.6: the standalone bundle (code and page sources) is never
        ;; served; compared case-insensitively for case-insensitive file systems
        [(and (pair? segs) (string-ci=? (car segs) "_server")) '(not-found . #f)]
        [else
         (let* ([rel (string-join segs "/")]
                [full (if (string=? rel "") out-dir (path-join out-dir rel))])
           (cond
             [(and (file-directory? full) (not (string-suffix? "/" path)))
              ;; chezstro-hxn: rebuilt from segments, so "//host" cannot become a host
              (cons 'redirect (encode-decoded-path (string-append (if (string=? base "/") "" (string-trim-right* base)) "/" rel "/")))]   ; chezstro-b7m
             [(file-directory? full)
              (let ([index (path-join full "index.html")])
                (if (file-exists? index) (cons 'file index) '(not-found . #f)))]
             [(file-regular? full) (cons 'file full)]
             [(file-regular? (string-append full ".html")) (cons 'file (string-append full ".html"))]
             [else '(not-found . #f)]))])))

  (define (string-trim-right* s) (if (string-suffix? "/" s) (substring s 0 (- (string-length s) 1)) s))

  (define (status-text code)
    (case code [(200) "OK"] [(301) "Moved Permanently"] [(302) "Found"] [(303) "See Other"]
               [(307) "Temporary Redirect"] [(308) "Permanent Redirect"] [(400) "Bad Request"] [(404) "Not Found"]
               [(405) "Method Not Allowed"] [(500) "Internal Server Error"]
               ;; chezstro-px0
               [(201) "Created"] [(202) "Accepted"] [(204) "No Content"] [(304) "Not Modified"]
               [(401) "Unauthorized"] [(403) "Forbidden"] [(409) "Conflict"] [(408) "Request Timeout"] [(410) "Gone"] [(411) "Length Required"]
               [(413) "Content Too Large"] [(415) "Unsupported Media Type"] [(422) "Unprocessable Content"]
               [(429) "Too Many Requests"] [(501) "Not Implemented"] [(502) "Bad Gateway"] [(503) "Service Unavailable"]
               ;; chezstro-x8u: any status a dev-request hook returns
               [else (cond [(< code 300) "OK"] [(< code 400) "Redirect"] [(< code 500) "Client Error"] [else "Server Error"])]))

  ;; chezstro-pfu.7.3
  ;; Does an Accept-Encoding value allow gzip? "gzip" or "*" with q > 0,
  ;; unless gzip itself is refused with q=0.
  (define (accepts-gzip? value)
    (and value
         (let* ([items (map (lambda (t)
                              (let* ([parts (map string-trim (string-split t #\;))]
                                     [q (exists (lambda (p)
                                                  (and (string-ci-prefix? "q=" p)
                                                       (string->number (substring p 2 (string-length p)))))
                                                (cdr parts))])
                                (cons (string-downcase (car parts)) (if (real? q) q 1))))
                            (string-split value #\,))]
                [q-of (lambda (name) (let ([i (assoc name items)]) (and i (cdr i))))])
           (let ([g (or (q-of "gzip") (q-of "x-gzip"))])
             (if g (> g 0) (let ([star (q-of "*")]) (and star (> star 0))))))))

  (define (string-ci-prefix? pre s)
    (and (>= (string-length s) (string-length pre))
         (string-ci=? pre (substring s 0 (string-length pre)))))

  ;; Text compresses; images, fonts (woff2 is compressed already), archives don't.
  (define (compressible-type? type)
    (let ([t (string-downcase (string-trim (car (string-split type #\;))))])
      (and (or (string-prefix? "text/" t)
          (member t '("application/json" "application/javascript" "application/xml" "application/manifest+json"
                      "application/ld+json" "application/rss+xml" "application/atom+xml" "image/svg+xml"
                      "application/wasm" "font/ttf" "font/otf" "application/vnd.ms-fontobject"))
          (string-suffix? "+json" t) (string-suffix? "+xml" t))
      #t)))

  ;; Responses served gzipped while the client accepts it (a thread
  ;; parameter set per request), and a cache of gzipped static files.
  (define accept-gzip? (make-thread-parameter #f))
  (define gzip-cache-key (make-thread-parameter #f))
  (define gzip-cache (make-hashtable string-hash string=?))
  (define gzip-cache-lock (make-mutex))
  (define gzip-cache-bytes 0)
  (define gzip-cache-limit (* 32 1024 1024))

  ;; An entry keeps the bytes it was made from, so a file changed under the
  ;; same size and mtime (cp -p, rsync -t) never gets another file's gzip.
  (define (cached-gzip key body)
    (let ([hit (and key (with-mutex gzip-cache-lock (hashtable-ref gzip-cache key #f)))])
      (if (and hit (bytevector=? (car hit) body))
          (cdr hit)
          (let* ([z (gzip-bytevector body)]
                 [gz (if (and z (< (bytevector-length z) (bytevector-length body))) z 'no)]
                 [cost (+ (bytevector-length body) (if (bytevector? gz) (bytevector-length gz) 0))])
            (when (and key (<= cost (quotient gzip-cache-limit 2)))
              (with-mutex gzip-cache-lock
                (let ([old (hashtable-ref gzip-cache key #f)])
                  (when old
                    (set! gzip-cache-bytes (- gzip-cache-bytes (+ (bytevector-length (car old)) (if (bytevector? (cdr old)) (bytevector-length (cdr old)) 0))))))
                (when (> (+ gzip-cache-bytes cost) gzip-cache-limit)
                  (hashtable-clear! gzip-cache)
                  (set! gzip-cache-bytes 0))
                (hashtable-set! gzip-cache key (cons body gz))
                (set! gzip-cache-bytes (+ gzip-cache-bytes cost))))
            gz))))

  ;; A strong ETag names exact bytes, so a gzipped body gets a weak one.
  (define (weaken-etag h)
    (if (and (string-ci-prefix? "etag:" h)
             (let ([v (string-trim (substring h 5 (string-length h)))]) (string-prefix? "\"" v)))
        (string-append "ETag: W/" (string-trim (substring h 5 (string-length h))))
        h))

  (define (vary-header extra)
    (if (exists (lambda (h) (and (string-ci-prefix? "vary:" h)
                                 (let ([v (string-downcase h)]) (or (string-contains v "accept-encoding") (string-contains v "*")))))
                extra)
        extra
        (append extra '("Vary: Accept-Encoding"))))

  ;; -> (values body extra-headers): gzipped with Content-Encoding when that
  ;; pays, and Vary: Accept-Encoding whenever the answer could differ.
  (define (gzip-negotiate type body extra accept? key)
    (let ([has? (lambda (name) (exists (lambda (h) (string-ci-prefix? name h)) extra))])
      (if (or (not (compressible-type? type))
              (has? "content-encoding:")
              (exists (lambda (h) (and (string-ci-prefix? "cache-control:" h) (string-contains (string-downcase h) "no-transform"))) extra)
              (not (gzip-available?)))
          (values body extra)
          (let ([extra (vary-header extra)])
            ;; a static file too big to cache is sent as it is, not
            ;; compressed again on every request
            (if (and accept? (>= (bytevector-length body) 1024)
                     (<= (bytevector-length body) (if key (quotient gzip-cache-limit 4) (* 64 1024 1024))))
                (let ([gz (cached-gzip key body)])
                  (if (bytevector? gz)
                      (values gz (append (map weaken-etag extra) '("Content-Encoding: gzip")))
                      (values body extra)))
                (values body extra))))))

  (define (respond fd code type body head? . extra-headers)
    (let*-values ([(body) (if (string? body) (string->utf8 body) body)]
                  ;; chezstro-pfu.7.3
                  [(body extra-headers)
                   (cond
                     ;; a 304 says which representation is current: Vary too
                     [(and (= code 304) (compressible-type? type) (gzip-available?)) (values body (vary-header extra-headers))]
                     [(or (< code 200) (= code 204) (= code 304))
                       (values body extra-headers)]
                     [else
                       (gzip-negotiate type body extra-headers (accept-gzip?) (gzip-cache-key))])])
     (let* (;; chezstro-pfu.7.2: these statuses have no body; sending one
           ;; would be read as the start of the next response
           [no-body? (or (< code 200) (= code 204) (= code 304))]
           [head? (or head? no-body?)]
           [head (string-append
                   (format "HTTP/1.1 ~a ~a\r\n" code (status-text code))
                   (if no-body? "" (format "Content-Type: ~a\r\n" type))
                   (if no-body? "" (format "Content-Length: ~a\r\n" (bytevector-length body)))
                   ;; chezstro-r4d.4: a page's own Cache-Control replaces the default
                   (if (exists (lambda (h) (string-ci=? "cache-control:" (substring h 0 (min 14 (string-length h))))) extra-headers)
                       ""
                       "Cache-Control: no-store\r\n")
                   (connection-header)   ; chezstro-pfu.7.2
                   (apply string-append (map (lambda (h) (string-append h "\r\n")) extra-headers))
                   "\r\n")])
      ;; one send for small responses (no Nagle wait between head and body)
      (if (or head? (> (bytevector-length body) 65536))
          (and (send-all fd (string->utf8 head)) (or head? (send-all fd body)))
          (send-all fd (bytevector-append* (string->utf8 head) body))))))

  ;; ------------------------------------------------------------ watching

  ;; Every watched file with its mtime: changes on edit, add, delete and rename.
  (define (watch-signature root)
    (let ([dirs (list (path-join root "src") (path-join root "public"))]
          [config (path-join root "chezstro.config.ss")]
          [dotenv (path-join root ".env")])   ; chezstro-pfu.5
      (map (lambda (f) (cons f (guard (c [#t 0]) (file-mtime f))))
           (append (apply append (map (lambda (d) (map (lambda (r) (path-join d r)) (directory-walk d))) dirs))
                   ;; chezstro-pfu.6: what content loaders read
                   (apply append (map (lambda (rel)
                                        (let ([p (path-join root rel)])
                                          (cond [(file-directory? p) (map (lambda (r) (path-join p r)) (loader-walk p))]
                                                [(file-exists? p) (list p)]
                                                [else '()])))
                                      (loader-watch-paths)))
                   (filter file-exists? (list config dotenv))))))

  ;; chezstro-2tg.2: signatures differ only in .css files
  (define (css-only-change? old new . maybe-islands-dir)
    (define islands-dir (and (pair? maybe-islands-dir) (string-append (car maybe-islands-dir) "/")))
    (define (index sig) (let ([h (make-hashtable string-hash string=?)]) (for-each (lambda (e) (hashtable-set! h (car e) (cdr e))) sig) h))
    (let* ([ho (index old)] [hn (index new)]
           [differs (lambda (h) (lambda (e) (not (equal? (hashtable-ref h (car e) #f) (cdr e)))))]
           [changed (append (filter (differs hn) old) (filter (differs ho) new))])
      ;; an island's stylesheet is added by its script, which a swap keeps
      (and (pair? changed)
           (for-all (lambda (e) (and (let ([f (string-downcase (car e))])   ; chezstro-ui2.1: and Sass
                                       (or (string-suffix? ".css" f) (string-suffix? ".scss" f) (string-suffix? ".sass" f)))
                                     (not (and islands-dir (string-prefix? islands-dir (car e))))))
                    changed))))

;; chezstro-ui2.4
  ;; Signatures differ only in island files that were and still are there:
  ;; pages remount their islands. A helper in a subfolder counts only when
  ;; every island is compiled (a plain .js island's imports stay cached).
  (define (islands-only-change? old new islands-dir)
    (let* ([dir (string-append islands-dir "/")]
           [index (lambda (sig) (let ([h (make-hashtable string-hash string=?)]) (for-each (lambda (e) (hashtable-set! h (car e) (cdr e))) sig) h))]
           [ho (index old)] [hn (index new)]
           [changed (append (filter (lambda (e) (not (equal? (hashtable-ref hn (car e) #f) (cdr e)))) old)
                            (filter (lambda (e) (not (hashtable-contains? ho (car e)))) new))]
           [top? (lambda (f) (not (string-index (substring f (string-length dir) (string-length f)) #\/)))]
           [plain? (lambda (f) (let ([f (string-downcase f)]) (or (string-suffix? ".js" f) (string-suffix? ".mjs" f))))]
           ;; scripts only: CSS under src/islands/ reloads the page
           [script? (lambda (f) (let ([f (string-downcase f)])
                                  (exists (lambda (x) (string-suffix? x f)) '(".js" ".mjs" ".ts" ".tsx" ".jsx" ".svelte" ".ss"))))]   ; chezstro-88b.4: .ss
           ;; a plain file another plain file imports ("./util.js") is a helper the
           ;; browser keeps in its module map: the page reloads
           [imported? (lambda (f)
                        (let ([stem (string-append "/" (path-root (path-last f)))])   ; ./util, ../util
                          (exists (lambda (e) (and (not (string=? (car e) f)) (string-prefix? dir (car e)) (plain? (car e))
                                                   (let ([s (guard (c [#t #f]) (read-file-string (car e)))])
                                                     (and (string? s) (string-contains s stem)))))
                                  new)))])
      (and (pair? changed)
           (for-all (lambda (e) (script? (car e))) changed)
           (not (exists (lambda (e) (and (top? (car e)) (plain? (car e)) (imported? (car e)))) (filter (lambda (e) (string-prefix? dir (car e))) changed)))
           (for-all (lambda (e) (and (string-prefix? dir (car e)) (hashtable-contains? ho (car e)) (hashtable-contains? hn (car e))))
                    changed)
           (or (for-all (lambda (e) (top? (car e))) changed)
               (not (exists (lambda (e) (and (string-prefix? dir (car e)) (top? (car e)) (plain? (car e)))) new))))))

  (define (error-page message)
    (sxml->html
      `(html (head (meta (@ (charset "utf-8"))) (title "Build error · chezstro")
                   (style "body{font:15px/1.5 ui-monospace,Menlo,monospace;background:#1d1a16;color:#f4ead8;margin:0;padding:2rem}
h1{color:#ff8a65;font-size:1.1rem}pre{white-space:pre-wrap;background:#2a2520;padding:1rem;border-radius:6px;border-left:4px solid #ff8a65}")
                   (script (*raw* "window.__chzErrorPage = true;"))   ; chezstro-2tg.2
                   (script (*raw* ,livereload-js)))
             (body (h1 "chezstro: build failed") (pre ,message)
                   (p "Fix the file and save; this page reloads automatically.")))))

  ;; ------------------------------------------------------------ servers

  (define (log-request method path code start)
    (log-line (current-output-port) "  ~a ~a ~a ~ams\n" method path code (- (real-time) start)))   ; chezstro-pfu.7.1

  ;; chezstro-8y4
  ;; One thread per connection (at most max-connections at once), so a slow
  ;; client cannot hold up others.
  ;; chezstro-pfu.7.1: pages render concurrently too: their state is per
  ;; thread. Only dev serializes them, because it rebuilds the project in
  ;; whichever request notices a change.
  (define max-connections 64)
  (define render-lock (make-mutex))
  (define serialize-renders? #f)
  (define (with-render-lock thunk)
    (if serialize-renders? (with-mutex render-lock (thunk)) (thunk)))
  (define slots-lock (make-mutex))
  (define slots-free (make-condition))
  (define active-connections 0)

  (define (acquire-slot!)
    (with-mutex slots-lock
      (let wait ()
        (when (>= active-connections max-connections)
          (condition-wait slots-free slots-lock)
          (wait)))
      (set! active-connections (+ active-connections 1))))

  (define (release-slot!)
    (with-mutex slots-lock
      (set! active-connections (- active-connections 1))
      (condition-signal slots-free)))

;; chezstro-n6c
  ;; A seed for random from /dev/urandom (1 .. 2^32-1), or the clock without it.
  (define (fresh-random-seed)
    (let ([n (guard (c [#t (+ (time-nanosecond (current-time)) (* 1000000000 (modulo (time-second (current-time)) 4)))])
               (call-with-port (open-file-input-port "/dev/urandom")
                 (lambda (p) (bytevector-u32-ref (get-bytevector-n p 4) 0 (endianness little)))))])
      (+ 1 (modulo n 4294967295))))

  (define (serve-loop host port handler banner)
    (let-values ([(fd port) (open-listener host port)])
      (banner port)
      (let loop ()
        (let ([client (c-accept fd 0 0)])
          (when (>= client 0)
            (acquire-slot!)
            (fork-thread
              (lambda ()
                (random-seed (fresh-random-seed))   ; chezstro-n6c: a thread starts with the same state as every other
                (dynamic-wind
                  void
                  (lambda () (handle-connection client handler))
                  (lambda () (lingering-close client) (release-slot!))))))
          (loop)))))

  ;; chezstro-pfu.7.2
  ;; Requests on one connection, one after another, while both sides want
  ;; to keep it open: HTTP/1.1 unless "Connection: close", HTTP/1.0 only
  ;; with "Connection: keep-alive". Errors, the request limit, and a nearly
  ;; full server close it.
  ;; Close after telling the client we're done (FIN), and read away what it
  ;; already sent (unanswered pipelined requests): closing with unread data
  ;; would reset the connection or leave the client hanging. At most ~0.5 s,
  ;; so a closing connection frees its slot quickly.
  (define (lingering-close fd)
    (c-shutdown fd 1)   ; SHUT_WR
    (c-setsockopt fd SOL_SOCKET SO_RCVTIMEO (timeval-ms-bytes 250) 16)
    (let ([buf (make-bytevector 4096)] [deadline (+ (real-time) 500)])
      (let loop ()
        (when (and (< (real-time) deadline) (> (c-recv fd buf 4096 0) 0))
          (loop))))
    (c-close fd))

;; chezstro-u94
  (define (bad-request-target? target)
    (or (string=? target "")   ; two spaces in the request line
        (exists (lambda (c) (or (char<? c #\x21) (char=? c #\x7f))) (string->list target))))
  ;; RFC 9110's tchar
  (define (method-token? m)
    (and (> (string-length m) 0)
         (for-all (lambda (c) (or (and (char<? c #\x80) (or (char-alphabetic? c) (char-numeric? c)))
                                  (memv c (string->list "!#$%&'*+-.^_`|~"))))
                  (string->list m))))

  (define (handle-connection client handler)
    (c-setsockopt client SOL_SOCKET SO_RCVTIMEO (timeval-bytes 1) 16)
    (c-setsockopt client SOL_SOCKET SO_SNDTIMEO (timeval-bytes 5) 16)   ; chezstro-hxn
    (guard (c [#t (log-line (current-output-port) "  request error: ~a\n" (condition->string c))])
      (parameterize ([send-failed (box #f)])
      (let loop ([pending #vu8()] [count 0])
        (let-values ([(req leftover) (read-request-head client pending (if (= count 0) request-deadline-ms idle-ms))])
          (cond
            [(eq? req 'bad) (respond client 400 "text/plain" "bad request: malformed Content-Length or header name" #f)]   ; chezstro-pfu.7.2
            [(eq? req 'too-large) (respond client 413 "text/plain" "request body too large" #f)]
            [(eq? req 'timeout) (respond client 408 "text/plain" "request body timed out" #f)]   ; chezstro-3kh
            [(eq? req 'chunked) (respond client 411 "text/plain" "chunked request bodies are not supported; send Content-Length" #f)]
            [req
             (let* ([head (car req)]
                    [line (car (string-split head #\newline))]
                    [parts (string-split (string-trim line) #\space)])
               (if (or (< (length parts) 2)
                       ;; chezstro-u94: no control bytes in the target (a bare CR in
                       ;; the query would reach a Location header and the log)
                       (bad-request-target? (cadr parts))
                       ;; and a method of token characters (it's logged, and pages see it)
                       (not (method-token? (car parts))))
                   (respond client 400 "text/plain" "bad request" #f)
                   (let* ([headers (parse-headers head)]
                          ;; every Connection header, as comma-separated tokens
                          [tokens (apply append
                                         (map (lambda (h) (map (lambda (t) (string-downcase (string-trim t))) (string-split (cdr h) #\,)))
                                              (filter (lambda (h) (string=? (car h) "connection")) headers)))]
                          [http11? (and (= (length parts) 3) (string=? (caddr parts) "HTTP/1.1"))]
                          [keep (and (if http11? (not (member "close" tokens)) (and (member "keep-alive" tokens) #t))
                                     (< (+ count 1) max-requests)
                                     (< active-connections (- max-connections 16)))])
                     ;; chezstro-px0: headers and body for on-demand pages
                     (parameterize ([keep-alive? keep] [client-http11? http11?]   ; chezstro-2tg.8
                                    ;; chezstro-pfu.7.3: every Accept-Encoding line, joined
                                    [accept-gzip? (let ([vs (map cdr (filter (lambda (h) (string=? (car h) "accept-encoding")) headers))])
                                                    (and (pair? vs) (accepts-gzip? (string-join vs ","))))]
                                    [gzip-cache-key #f])
                       (handler client (car parts) (cadr parts) headers (cdr req)))
                     (when (and keep (not (unbox (send-failed)))) (loop leftover (+ count 1))))))]
            [else (void)]))))))   ; closed, garbage or idle: just close

  ;; chezstro-hxn: encode the path, keep ?query and #hash as written
  ;; chezstro-b7m
  ;; A decoded path, encoded again: its % is a character now, not an
  ;; escape (/%2541 is the page "%41", not "A")
  (define (encode-decoded-path p) (encode-path (string-replace-all p "%" "%25")))

  (define (encode-path-part u)
    (let ([cut (let ([q (string-index u #\?)] [h (string-index u #\#)])
                 (cond [(and q h) (min q h)] [else (or q h)]))])
      (if cut
          (string-append (encode-path (substring u 0 cut)) (substring u cut (string-length u)))
          (encode-path u))))

  ;; chezstro-9ms: configured redirects answer before files are looked up.
  (define (redirect-for redirects path base)
    (if (or (null? redirects) (exists (lambda (c) (char<? c #\space)) (string->list path)))
        (values #f #f)
        (let ([p (cond [(string=? base "/") path]
                       [(string=? path (string-trim-right* base)) "/"]
                       [(string-prefix? (string-append (string-trim-right* base) "/") path)
                        (substring path (string-length (string-trim-right* base)) (string-length path))]
                       [else #f])])
          (if p
              (let-values ([(dest status) (find-redirect redirects p)])
                (values (and dest (if (or (string=? base "/") (not (string-prefix? "/" dest)))
                                      dest (encode-path-part (path-join base dest))))
                        status))
              (values #f #f)))))

  (define (serve-static client method raw-path headers out-dir base start redirects)  ; chezstro-r4d.4
    (let* ([head? (string=? method "HEAD")]
           [path (decode-url-path raw-path)]
           [query (let ([q (string-index raw-path #\?)]) (if q (substring raw-path q (string-length raw-path)) ""))]
           [r (let-values ([(dest status) (redirect-for redirects path base)])
                (if dest
                    (list 'moved (if (string-index dest #\?) dest (string-append dest query)) status)
                    (resolve-request-path out-dir path base)))])
      (case (car r)
        [(moved)
         (respond client (caddr r) "text/plain" "" head? (string-append "Location: " (cadr r)))
         (log-request method raw-path (caddr r) start)]
        [(file)
         (if cache-static?
             ;; chezstro-r4d.4
             (let* ([file (cdr r)]
                    [mtime (file-modification-time file)]
                    [secs (time-second mtime)]
                    [bytes (read-file-bytes file)]
                    ;; chezstro-r4d.8: nanoseconds, so a same-second rebuild changes it
                    [etag (format "W/\"~x-~x-~x\"" (bytevector-length bytes) secs (time-nanosecond mtime))]
                    [modified (http-date secs)]
                    [h (lambda (name) (let ([p (assoc name headers)]) (and p (cdr p))))]
                    [inm (h "if-none-match")]
                    [fresh? (if inm
                                (or (string=? (string-trim inm) "*") (and (string-contains inm etag) #t))
                                (equal? (h "if-modified-since") modified))]
                    [validators (list (string-append "Cache-Control: " (static-cache-control base path))
                                      (string-append "ETag: " etag)
                                      (string-append "Last-Modified: " modified))])
               (if fresh?
                   (begin (send-all client (string->utf8 (string-append "HTTP/1.1 304 Not Modified\r\n"
                                                                        (apply string-append (map (lambda (v) (string-append v "\r\n")) validators))
                                                                        (if (and (compressible-type? (mime-type file)) (gzip-available?)) "Vary: Accept-Encoding\r\n" "")   ; chezstro-pfu.7.3
                                                                        (connection-header) "\r\n")))   ; chezstro-pfu.7.2
                          (log-request method raw-path 304 start))
                   (begin (parameterize ([gzip-cache-key (string-append file "|" etag)])   ; chezstro-pfu.7.3
                            (apply respond client 200 (mime-type file) bytes head? validators))
                          (log-request method raw-path 200 start))))
             (begin (respond client 200 (mime-type (cdr r)) (read-file-bytes (cdr r)) head?)
                    (log-request method raw-path 200 start)))]
        [(redirect)   ; chezstro-x71: the query goes along, as with on-demand pages
         (respond client 301 "text/plain" "" head? (string-append "Location: " (cdr r) query))
         (log-request method raw-path 301 start)]
        [else
         (let ([nf (path-join out-dir "404.html")])
           (respond client 404 "text/html; charset=utf-8"
                    (if (file-exists? nf) (read-file-bytes nf) "<h1>404 Not Found</h1>") head?)
           (log-request method raw-path 404 start))])))

  ;; chezstro-px0
  ;; Redirects and files in out-dir first, then on-demand routes, then 404.
  (define (serve-request client method raw-path headers body out-dir base start redirects project)
    (let* ([path (decode-url-path raw-path)]
           [get? (member method '("GET" "HEAD"))]
           [static-hit? (and get?
                             (let-values ([(dest status) (redirect-for redirects path base)])
                               (or dest (memq (car (resolve-request-path out-dir path base)) '(file redirect)))))])
      (cond
        ;; chezstro-pfu.2
        [(and project (action-path project path base)) => (lambda (m) (serve-action client method raw-path headers body project m start))]
        [(and project (island-path path base)) => (lambda (name) (serve-island client method raw-path headers body project name start))]   ; chezstro-pfu.4
        [static-hit? (serve-static client method raw-path headers out-dir base start redirects)]
        [(and project (on-demand-match project path base))
         => (lambda (m)
              (let ([fmt (alist-ref (project-config project) 'format 'directory)])
                (if (and get? (eq? (route-kind (car m)) 'page) (not (member fmt '(file "file")))
                         (not (string-suffix? "/" (caddr m))))
                    ;; chezstro-hxn: one canonical URL per page, like static pages
                    (let ([q (let ([i (string-index raw-path #\?)]) (if i (substring raw-path i (string-length raw-path)) ""))])
                      (respond client 301 "text/plain" "" (string=? method "HEAD")
                               (string-append "Location: " (encode-decoded-path (canonical-page-path base (caddr m))) q))   ; chezstro-a7o, chezstro-b7m
                      (log-request method raw-path 301 start))
                    (serve-on-demand client method raw-path headers body project (car m) (cadr m) (caddr m) start
                                     (rewrite-matcher project out-dir base)))))]   ; chezstro-pfu.1
        ;; chezstro-cgd: a locale's page that only the fallback locale has, on demand
        [(and project get? (on-demand-fallback project path base))
         => (lambda (dest)
              (let ([q (let ([i (string-index raw-path #\?)]) (if i (substring raw-path i (string-length raw-path)) ""))])
                (respond client 302 "text/plain" "" (string=? method "HEAD") (string-append "Location: " (encode-decoded-path dest) q))   ; chezstro-b7m
                (log-request method raw-path 302 start)))]
        [get? (serve-static client method raw-path headers out-dir base start redirects)]
        [else (respond client 405 "text/plain" "method not allowed" #f)
              (log-request method raw-path 405 start)])))

;; chezstro-a7o
  ;; A page's URL with its trailing slash and base, from its segments: //evil.com
  ;; is /evil.com/, never another host.
  (define (canonical-page-path base path)
    (let ([segs (path-split-segments path)])
      (string-append (if (string=? base "/") "" (string-trim-right* base))
                     (if (null? segs) "/" (string-append "/" (string-join segs "/") "/")))))

;; chezstro-cgd
  ;; /fr/live/ when only /live/ renders on demand and fr falls back to en ->
  ;; "/live/" with base, or #f. Pages only, as the build's fallbacks: not
  ;; endpoints. The target is the page's canonical URL (its trailing slash).
  (define (on-demand-fallback project path base)
    (let ([prefix (if (string=? base "/") "" (string-trim-right* base))]
          [dir? (not (member (alist-ref (project-config project) 'format 'directory) '(file "file")))])
      (and (or (string=? prefix "") (under-base? base path))
           (let ([target (parameterize ([current-config (project-config project)])
                           (i18n-fallback-path
                             (let ([rest (substring path (string-length prefix) (string-length path))]) (if (string=? rest "") "/" rest))
                             (lambda (target)
                               (let ([m (on-demand-match project (string-append prefix target) base)])
                                 (and m (eq? (route-kind (car m)) 'page))))))])
             (and target
                  (let ([dest (string-append prefix target (if (and dir? (not (string-suffix? "/" target))) "/" ""))])
                    (and (not (string-prefix? "//" dest)) dest)))))))

  ;; -> (route params base-less-path) or #f
  (define (on-demand-match project path base)
    (let ([p (cond [(exists (lambda (c) (or (char<? c #\space) (char=? c #\delete))) (string->list path)) #f]
                   [(string=? base "/") path]
                   [(under-base? base path)
                    (let ([rest (substring path (string-length (string-trim-right* base)) (string-length path))])
                      (if (string=? rest "") "/" rest))]
                   [else #f])]
          [fmt (let ([f (alist-ref (project-config project) 'format 'directory)]) (if (string? f) (string->symbol f) f))])
      (and p
           (let loop ([routes (project-on-demand project)])
             (and (pair? routes)
                  (let ([params (or (route-match (car routes) p fmt)
                                    ;; chezstro-hxn: file format also answers without .html
                                    (and (eq? fmt 'file) (not (string=? p "/")) (not (string-suffix? ".html" p))
                                         (eq? (route-kind (car routes)) 'page)
                                         (route-match (car routes) (string-append (string-trim-right* p) ".html") fmt)))])
                    (if params (list (car routes) params p) (loop (cdr routes)))))))))

  ;; chezstro-pfu.1
  ;; For middleware rewrites, (next "/path"): target is a URL path including
  ;; base, like a redirect. An on-demand route -> (route params path); else a
  ;; built file, or the 404 page, as a response.
  (define (rewrite-matcher project out-dir base)
    (lambda (target)
      (let ([full (decode-url-path target)])
        (cond
          [(not (or (string=? base "/") (under-base? base full))) (rewrite-not-found out-dir)]
          [(on-demand-match project full base) => (lambda (m) m)]
          [(let ([r (resolve-request-path out-dir full base)])
             (case (car r)
               [(file) (cdr r)]
               ;; a directory page without its slash: follow it
               [(redirect) (let ([r2 (resolve-request-path out-dir (decode-url-path (cdr r)) base)])
                             (and (eq? (car r2) 'file) (cdr r2)))]
               [else #f]))
           => (lambda (file) (response (read-file-bytes file) 200 (list (cons "Content-Type" (mime-type file)))))]
          [else (rewrite-not-found out-dir)]))))

  (define (rewrite-not-found out-dir)
    (let ([nf (path-join out-dir "404.html")])
      (response (if (file-exists? nf) (read-file-bytes nf) "<h1>404 Not Found</h1>") 404
                '(("Content-Type" . "text/html; charset=utf-8")))))

  (define (serve-on-demand client method raw-path headers body project route params path start rematch)
    (let* ([req (make-request method path raw-path headers body)]
           [res (guard (c [#t (let ([msg (condition->string c)])
                                (log-line (current-output-port) "  error rendering ~a:\n  ~a\n" raw-path (string-replace-all msg "\n" "\n  "))   ; chezstro-pfu.7.1
                                (response (if (project-dev? project) (error-page msg) (server-error-page project))   ; chezstro-m3c
                                          500 '(("Content-Type" . "text/html; charset=utf-8"))))])
                  (with-render-lock (lambda () (render-on-demand project route params req rematch))))])   ; chezstro-pfu.7.1
      (send-rendered client method raw-path res start
                     (if (eq? (route-kind route) 'page) "text/html; charset=utf-8" (mime-type path)))))

;; chezstro-m3c
  ;; The site's 500 page (src/pages/500.ss, built to 500.html), as Astro
  ;; renders it; the bare one without it
  (define (server-error-page project)
    (let ([f (path-join (project-out-dir project) "500.html")])
      (or (and (file-regular? f) (guard (c [#t #f]) (read-file-bytes f)))
          "<h1>500 Internal Server Error</h1>")))

  ;; chezstro-pfu.2: split out of serve-on-demand, shared with actions
  (define (send-rendered client method raw-path res start default-type)
    (let* ([hs (response-headers res)]
           [type (let ([h (find (lambda (h) (string-ci=? (car h) "content-type")) hs)])
                   (cond [h (cdr h)]
                         ;; chezstro-hxn
                         [(equal? (response-body res) "") "text/plain"]
                         [else default-type]))]
           [extra (map (lambda (h) (string-append (car h) ": " (cdr h)))
                       (filter (lambda (h) (not (string-ci=? (car h) "content-type"))) hs))])
      (if (stream-body? (response-body res))   ; chezstro-2tg.8
          (log-request method raw-path
                       (if (send-stream client (response-status res) type (stream-body-proc (response-body res)) (string=? method "HEAD") extra raw-path)
                           (response-status res)
                           (format "~a, cut short" (response-status res)))
                       start)
          (begin
            (apply respond client (response-status res) type (response-body res) (string=? method "HEAD") extra)
            (log-request method raw-path (response-status res) start)))))

  ;; chezstro-2tg.8
  ;; Chunked transfer: the head now, then a chunk per (send x). Not
  ;; compressed. If the producer fails after the head went out, the stream
  ;; is cut short (no final chunk) and the connection closed, so the client
  ;; can tell it is incomplete.
  ;; chezstro-2tg.8: open streams are capped below the connection limit, so
  ;; long ones (server-sent events) can't take every connection
  (define max-streams (quotient max-connections 2))
  (define open-streams 0)
  (define streams-lock (make-mutex))

  ;; -> #t when the stream ended normally (or had no body), #f when cut short
  (define (send-stream fd code type proc head? extra raw-path)
    (let* ([no-body? (or (= code 204) (= code 304))]
           ;; HTTP/1.0: the body runs until the connection closes
           [chunked? (client-http11?)]
           [fail-box (send-failed)]   ; this connection's, whichever thread sends
           [close! (lambda () (when fail-box (set-box! fail-box #t)))]
           [admitted? (or head? no-body?
                          (with-mutex streams-lock
                            (and (< open-streams max-streams) (begin (set! open-streams (+ open-streams 1)) #t))))])
      (if (not admitted?)
          (begin
            (respond fd 503 "text/plain" "too many open streams; try again shortly" #f "Retry-After: 5")
            #f)
          (let ([head (string-append
                        (format "HTTP/1.1 ~a ~a\r\n" code (status-text code))
                        (if no-body? "" (format "Content-Type: ~a\r\n~a" type (if chunked? "Transfer-Encoding: chunked\r\n" "")))
                        (if (exists (lambda (h) (string-ci-prefix? "cache-control:" h)) extra) "" "Cache-Control: no-store\r\n")
                        ;; buffering proxies (nginx) would hold the chunks back
                        (if (exists (lambda (h) (string-ci-prefix? "x-accel-buffering:" h)) extra) "" "X-Accel-Buffering: no\r\n")
                        (if chunked? (connection-header) "Connection: close\r\n")
                        (apply string-append (map (lambda (h) (string-append h "\r\n")) extra))
                        "\r\n")])
            (unless chunked? (close!))   ; the end of the body is the close
            (if (or head? no-body?)
                (begin (send-all fd (string->utf8 head)) #t)
                (dynamic-wind
                  void
                  (lambda ()
                    (and (send-all fd (string->utf8 head))
                         (let* ([lock (make-mutex)]
                                [done? #f]   ; once set, send never touches fd again
                                [gone (condition (make-error) (make-who-condition 'send)
                                                 (make-message-condition "the stream has ended (the client went away, or the response is finished)"))]
                                [send (lambda (x)
                                        (let ([bv (cond [(bytevector? x) x]
                                                        [(string? x) (string->utf8 x)]
                                                        [else (error 'send "send takes a string, a bytevector or an SXML element" x)])])
                                          (with-mutex lock   ; one chunk at a time, from any thread
                                            (when done? (raise gone))
                                            (when (> (bytevector-length bv) 0)   ; an empty chunk would end the stream
                                              (unless (parameterize ([send-failed fail-box])
                                                        (send-all fd (if chunked?
                                                                         (bytevector-append* (string->utf8 (format "~x\r\n" (bytevector-length bv))) bv (string->utf8 "\r\n"))
                                                                         bv)))
                                                (set! done? #t)
                                                (raise gone))))))]
                                [finish! (lambda () (with-mutex lock (set! done? #t)))])
                           (guard (c [(eq? c gone) (finish!) (close!) #f]   ; the client went away
                                     [#t (finish!)
                                         (log-line (current-output-port) "  error streaming ~a (the response was cut short):\n  ~a\n"
                                                   raw-path (string-replace-all (condition->string c) "\n" "\n  "))
                                         (close!)
                                         #f])
                             ;; however proc leaves (a return, an error, a continuation), send is dead after
                             (dynamic-wind void (lambda () (proc send)) finish!)
                             (when chunked? (send-all fd (string->utf8 "0\r\n\r\n")))
                             #t))))
                  (lambda () (with-mutex streams-lock (set! open-streams (- open-streams 1))))))))))

  ;; chezstro-pfu.2
  ;; <base>_actions/name -> the action's symbol, or #f.
  (define (action-path project path base)
    (let ([p (cond [(string=? base "/") path]
                   [(under-base? base path) (substring path (string-length (string-trim-right* base)) (string-length path))]
                   [else #f])])
      (and p (project-actions project) (string-prefix? "/_actions/" p)
           (let ([name (substring p 10 (string-length p))])
             (and (> (string-length name) 0)
                  (for-all (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\- #\_)))) (string->list name))
                  (cons (string->symbol name) p))))))

;; chezstro-pfu.4
  ;; <base>_server-islands/Name -> "Name", or #f.
  (define (island-path path base)
    (let ([p (cond [(string=? base "/") path]
                   [(under-base? base path) (substring path (string-length (string-trim-right* base)) (string-length path))]
                   [else #f])])
      (and p (string-prefix? "/_server-islands/" p)
           (let ([name (substring p 17 (string-length p))])
             (and (valid-island-name? name) name)))))

  (define (serve-island client method raw-path headers body project name start)
    (let* ([req (make-request method (string-append "/_server-islands/" name) raw-path headers body)]
           [res (if (member method '("GET" "HEAD"))
                    (guard (c [#t (log-line (current-output-port) "  error in server island ~a:\n  ~a\n" name (string-replace-all (condition->string c) "\n" "\n  "))
                                  (response "the server island failed" 500 '(("Content-Type" . "text/plain; charset=utf-8")))])
                      (with-render-lock (lambda () (render-server-island project name req))))
                    (response-with-header (response "server islands are fetched with GET" 405 '(("Content-Type" . "text/plain")))
                                          "Allow" "GET"))])
      (send-rendered client method raw-path res start "text/html")))

  (define (json-error code status message)
    (response (string-append "{\"error\":{\"code\":\"" code "\",\"message\":\"" message "\",\"fields\":{}}}")
              status '(("Content-Type" . "application/json"))))

  (define (serve-action client method raw-path headers body project m start)
    (let* ([req (make-request method (cdr m) raw-path headers body)]
           [res (if (string=? method "POST")
                    (guard (c [#t (log-line (current-output-port) "  error in action ~a:\n  ~a\n" (car m) (string-replace-all (condition->string c) "\n" "\n  "))
                                  (json-error "internal-server-error" 500 "the action failed")])
                      (with-render-lock (lambda () (render-action project (car m) req))))
                    (response-with-header (json-error "method-not-allowed" 405 "actions are called with POST") "Allow" "POST"))])
      (send-rendered client method raw-path res start "application/json")))

;; chezstro-r4d.6
  ;; Host and port from args (--host/--port), else HOST/PORT, else the
  ;; defaults. HOST counts only as an IP address: some shells export the
  ;; machine name in it. -> (values host port), or raises.
  (define (ip-literal? s)   ; chezstro-r4d.8: dotted quad, or hex digits and colons
    (let ([cs (string->list s)])
      (and (> (string-length s) 0)
           (if (memv #\: cs)
               (and (for-all (lambda (c) (or (char-numeric? c) (memv (char-downcase c) '(#\a #\b #\c #\d #\e #\f #\: #\.)))) cs)
                    (guard (c [#t #f]) (and (parse-ipv6 s) #t)))
               (let ([parts (string-split s #\.)])
                 (and (= (length parts) 4)
                      (for-all (lambda (p) (let ([n (string->number p)])
                                             (and (> (string-length p) 0) (for-all char-numeric? (string->list p))
                                                  n (<= 0 n 255))))
                               parts)))))))

  (define (listen-address args)
    (define (arg name)
      (let loop ([as args])
        (cond [(null? as) #f]
              [(string=? (car as) name) (if (pair? (cdr as)) (cadr as) (error 'serve (format "~a needs a value" name)))]
              [(string-prefix? (string-append name "=") (car as)) (substring (car as) (+ 1 (string-length name)) (string-length (car as)))]
              [else (loop (cdr as))])))
    (let* ([h (or (arg "--host")
                  (let ([e (getenv "HOST")]) (and e (or (ip-literal? e) (string=? e "localhost")) e))   ; chezstro-r4d.8
                  "127.0.0.1")]
           [p (or (arg "--port") (let ([e (getenv "PORT")]) (and e (not (string=? e "")) e)) "4321")]
           [n (string->number p)])
      (unless (and n (exact? n) (integer? n) (<= 0 n 65535))
        (error 'serve (format "port must be a number from 0 to 65535, not ~s" p)))
      (values (if (string=? h "localhost") "127.0.0.1" h) n)))

  ;; The entry point of dist/_server/run: the bundled project in
  ;; <bundle>/project, its built files in the directory above the bundle.
  (define (serve-standalone bundle args)
    (let-values ([(host port) (listen-address args)])
      (parameterize ([build-out-dir-override (path-parent* bundle)])
        (serve-preview (path-join bundle "project") host port "serve"))))

  (define (path-parent* p)
    (let* ([p (string-trim-right* p)] [i (let loop ([i (- (string-length p) 1)])
                                            (cond [(< i 0) #f] [(char=? (string-ref p i) #\/) i] [else (loop (- i 1))]))])
      (cond [(not i) "."] [(= i 0) "/"] [else (substring p 0 i)])))

  (define (serve-preview root host port . label)   ; chezstro-r4d.6: label for the banner
    ;; chezstro-hxn: the opened project carries the config after integration hooks
    (let* ([project (guard (c [(env-error? c) (raise c)]   ; chezstro-pfu.5: missing variables stop the server
                              [#t (printf "  warning: could not load the project for on-demand pages:\n  ~a\n"
                                          (condition->string c))
                                  #f])
                      (open-project root #f))]
           [config (if project (project-config project) (load-config root))]
           [out-dir (if project (project-out-dir project) (path-join root (alist-ref config 'out-dir "dist")))]
           [base (alist-ref config 'base "/")]
           [redirects (parse-redirects (alist-ref config 'redirects '()))])
      (unless (file-directory? out-dir)
        (error 'preview (format "~a does not exist; run `chezstro build` first" out-dir)))
      (configure-body-limit! config)   ; chezstro-r4d.4
      (set! cache-static? #t)
      ;; chezstro-2tg.9
      (let ([why (guard (c [#t #f]) (islands-key-mismatch root))])
        (when why (printf "  warning: ~a\n" why)))
      (let ([project project])
      (serve-loop host port
        (lambda (client method raw-path headers body)
          (serve-request client method raw-path headers body out-dir base (real-time) redirects project))
        (lambda (port)
          (printf "\n  chezstro ~a  http://~a:~a~a~a\n\n" (if (pair? label) (car label) "preview") (host-for-url host) port base
                  (if (and project (pair? (project-on-demand project)))
                      (format "  (~a on-demand route~a)" (length (project-on-demand project))
                              (if (= 1 (length (project-on-demand project))) "" "s"))
                      ""))
          (flush-output-port (current-output-port)))))))

;; chezstro-ui2.9
  ;; /__chezstro/toolbar/<id>/<file>: a file in the folder of app id's entry
  ;; (its entry, and what it imports). -> (status content-type body)
  (define toolbar-module
    (case-lambda
      [(root raw-path) (toolbar-module* root raw-path (active-integrations))]
      ;; chezstro-ase: the dev server's project, as dev-request hooks use
      [(root raw-path project)
       (toolbar-module* root raw-path (if project (project-integrations project) (active-integrations)))]))
  (define (toolbar-module* root raw-path integrations)
    (let* ([rest (substring raw-path (string-length "/__chezstro/toolbar/") (string-length raw-path))]
           [rest (let ([q (string-index rest #\?)]) (if q (substring rest 0 q) rest))]
           [segs (string-split (url-decode rest) #\/)]
           [app (and (pair? segs)
                     (let ([a (find (lambda (na) (equal? (cdr (assq 'id (cdr na))) (car segs))) (dev-toolbar-apps integrations))])
                       (and a (cdr a))))]
           [not-found (list 404 "text/plain; charset=utf-8" "no such toolbar file")])
      (cond
        ;; no dotfiles (.env), no control characters, only what a module
        ;; loads: scripts, styles, data, images, fonts
        [(or (not app) (null? (cdr segs))
             (exists (lambda (s) (or (string=? s "") (char=? (string-ref s 0) #\.)
                                     (exists (lambda (c) (or (char<? c #\space) (char=? c #\delete))) (string->list s))))
                     (cdr segs))
             (not (exists (lambda (x) (string-suffix? x (string-downcase (car (last-pair segs)))))
                          '(".js" ".mjs" ".css" ".json" ".svg" ".png" ".jpg" ".jpeg" ".gif" ".webp" ".avif" ".woff" ".woff2"))))
         not-found]
        [else
         (let* ([entry (cdr (assq 'entry app))]
                [dir (path-parent (path-join root entry))]
                [file (path-join dir (string-join (cdr segs) "/"))]
                ;; and no links on the way, from the project down
                [linked? (let loop ([p root]
                                    [rest (append (let ([e (string-split entry #\/)]) (reverse (cdr (reverse e)))) (cdr segs))])
                           (and (pair? rest)
                                (let ([q (path-join p (car rest))])
                                  (or (file-symbolic-link? q) (loop q (cdr rest))))))])
           (if (and (file-regular? file) (not linked?))
               (list 200 (mime-type file) (read-file-bytes file))
               not-found))])))

  ;; chezstro-x8u: dev-request hooks; the first non-#f answer wins.
  ;; -> (status content-type body) or #f
  ;; chezstro-ase: with the open project, hooks see what pages see (dev
  ;; mode, so drafts; the env; components)
  (define dev-middleware
    (case-lambda
      ;; without a project, hooks run outside the page context (no dev mode,
      ;; env or components): the dev server passes its project
      [(method raw-path) (dev-middleware* method raw-path (active-integrations))]
      [(method raw-path project)
       (cond
         [(not project) (dev-middleware* method raw-path (active-integrations))]
         ;; no hooks, no context to set up
         [(null? (integration-procs (project-integrations project) 'dev-request)) #f]
         [else (with-project project (lambda () (dev-middleware* method raw-path (project-integrations project))))])]))
  (define (dev-middleware* method raw-path integrations)
    (let loop ([hooks (integration-procs integrations 'dev-request)])
      (if (null? hooks)
          #f
          (let ([r (guard (c [#t (list 500 "text/html; charset=utf-8"
                                       (error-page (format "integration ~a (dev-request):\n~a" (car (car hooks)) (condition->string c))))])
                     ((cdr (car hooks)) method raw-path))])
            (cond
              [(not r) (loop (cdr hooks))]
              [(and (list? r) (= (length r) 3) (fixnum? (car r)) (<= 100 (car r) 599)
                    (string? (cadr r)) (or (string? (caddr r)) (bytevector? (caddr r))))
               r]
              [else (list 500 "text/plain; charset=utf-8"
                          (format "integration ~a: dev-request must return #f or (status content-type body)" (car (car hooks))))])))))

;; chezstro-r4d.7
  ;; ------------------------------------------------------------ dev conveniences
  (define (browse-url url)
    (system (format "~a '~a' >/dev/null 2>&1 &" (if macos? "open" "xdg-open")
                    (string-replace-all url "'" "%27"))))

  ;; The URL to open in a browser: wildcard binds are reached via localhost.
  (define (browse-address host port base)
    (format "http://~a:~a~a" (if (member host '("::" "0.0.0.0")) "localhost" (host-for-url host)) port base))

  ;; One command per line on stdin: o(pen), r(ebuild), q(uit), h(elp).
  (define (start-hotkeys! actions)
    ;; chezstro-r4d.8: if the job is later put in the background, read fails
    ;; with EIO instead of the whole server being stopped
    (c-signal SIGTTIN SIG_IGN)
    (fork-thread
      (lambda ()
        (let ([buf (make-bytevector 256)])
          (let loop ([acc '()])
            ;; chezstro-e11: started with `&` and brought back with `fg`, or
            ;; stopped with ^Z: wait while another job owns the terminal, and
            ;; retry a read that a signal or a move to the background broke
            ;; (EINTR, EIO). Only end of input (0) stops the reader.
            (if (not (foreground-terminal?))
                (begin (sleep (make-time 'time-duration 0 1)) (loop acc))
            (let ([n (with-locked buf (lambda () (c-read* 0 buf 256)))])
              (cond
                [(< n 0) (sleep (make-time 'time-duration 200000000 0)) (loop acc)]
                [(= n 0) (void)]
                [else
                (let scan ([i 0] [acc acc])
                  (cond
                    [(= i n) (loop acc)]
                    [(= (bytevector-u8-ref buf i) 10)
                     (let* ([line (string-downcase (string-trim (utf8->string (u8-list->bytevector (reverse acc)))))]
                            [a (and (> (string-length line) 0) (assv (string-ref line 0) actions))])
                       (when a ((cdr a)))
                       (scan (+ i 1) '()))]
                    [else (scan (+ i 1) (cons (bytevector-u8-ref buf i) acc))]))]))))))))

;; chezstro-dkj
  ;; Where dev builds: never the build's dist/, which keeps what `chezstro
  ;; build` made (no drafts, its CSP, its server bundle), as in Astro. The
  ;; cache's manifests and island key belong to that build too, so a build
  ;; with this override leaves them alone.
  (define (dev-out-dir root) (path-join root ".chezstro-cache" "dev"))

  (define (serve-dev root host port . options)   ; chezstro-r4d.7: (open . #t) (hotkeys . #t)
    (set! serialize-renders? #t)   ; chezstro-pfu.7.1
    (let ([dev-nonce (number->string (time-second (current-time)) 36)]   ; chezstro-2tg.2
          [build-id 0] [signature #f] [last-error #f] [out-dir #f] [base "/"] [redirects '()]
          [project #f]   ; chezstro-px0
          [full-id 0]   ; chezstro-2tg.2: the last rebuild pages must reload for
          [islands-id 0]   ; chezstro-ui2.4: the last one that remounts islands
          [css-id 0])   ; and the last CSS-only one, so both can land between polls
      (define (rebuild!)
        ;; chezstro-2tg.2: only .css files changed, and the build was and is
        ;; fine; full-id moves first (an unlucky poll can still pair them
        ;; wrong, and the next poll reloads)
        (let ([old signature] [ok-before (not last-error)])
          (set! signature (watch-signature root))
          (cond
            [(and old ok-before (css-only-change? old signature (path-join root "src" "islands"))) (set! css-id (+ build-id 1))]
            ;; chezstro-ui2.4
            [(and old ok-before (islands-only-change? old signature (path-join root "src" "islands")))
             (set! islands-id (+ build-id 1))]
            [else (set! full-id (+ build-id 1))]))
        (set! build-id (+ build-id 1))
        (guard (c [#t (set! last-error (condition->string c))
                      (log-line (current-output-port) "\n  build failed:\n  ~a\n\n" (string-replace-all last-error "\n" "\n  "))])
          (let* ([r (parameterize ([build-out-dir-override (dev-out-dir root)])   ; chezstro-dkj
                      (build-site root #t))]
                 [config (project-config (build-result-project r))])   ; chezstro-hxn: after hooks
            (set! out-dir (build-result-out-dir r))
            (set! project (build-result-project r))
            (set! base (alist-ref config 'base "/"))
            (set! redirects (parse-redirects (alist-ref config 'redirects '())))
            (configure-body-limit! config)   ; chezstro-r4d.4
            (set! last-error #f)
            (let ([n (length (build-result-pages r))])   ; chezstro-r4d.7
              (log-line (current-output-port) "  built ~a page~a in ~ams\n" n (if (= n 1) "" "s") (build-result-millis r)))))
        (flush-output-port (current-output-port)))
      (define (maybe-rebuild!)
        (with-mutex render-lock   ; chezstro-8y4: one build at a time
          (unless (equal? signature (watch-signature root)) (rebuild!))))
      (rebuild!)
      (serve-loop host port
        (lambda (client method raw-path headers body)
          (let ([start (real-time)])
            (cond
              [(string-prefix? "/__chezstro/build-id" raw-path)
               (maybe-rebuild!)
               (respond client 200 "text/plain"
                        ;; chezstro-2tg.2: a failed build reloads to show its error
                        ;; and a restarted server is always a full reload
                        (format "~a-~a ~a-~a ~a ~a" build-id dev-nonce (if last-error build-id full-id) dev-nonce islands-id css-id) #f)]   ; chezstro-ui2.4
              ;; chezstro-ui2.9: a dev toolbar app's module, and the files beside it
              [(string-prefix? "/__chezstro/toolbar/" raw-path)
               (maybe-rebuild!)
               (let ([r (if (and project (not (alist-ref (project-config project) 'dev-toolbar #t)))
                            (list 404 "text/plain; charset=utf-8" "the dev toolbar is off")
                            (toolbar-module root raw-path project))])   ; chezstro-ase
                 (respond client (car r) (cadr r) (caddr r) (string=? method "HEAD"))
                 (log-request method raw-path (car r) start))]
              ;; chezstro-x8u
              [(begin (maybe-rebuild!)
                      (and (not last-error)
                           (with-mutex render-lock
                             (dev-middleware method raw-path project))))   ; chezstro-ase
               => (lambda (r)
                    (respond client (car r) (cadr r) (caddr r) (string=? method "HEAD"))
                    (log-request method raw-path (car r) start))]
              [else
               (maybe-rebuild!)
               (if (or last-error (not out-dir))
                   (begin (respond client 500 "text/html; charset=utf-8" (error-page (or last-error "no build yet")) #f)
                          (log-request method raw-path 500 start))
                   (serve-request client method raw-path headers body out-dir base start redirects project))])))
        (lambda (port)
          (printf "\n  chezstro dev  http://~a:~a~a\n  watching src/, public/, the config, .env and loader data for changes\n" (host-for-url host) port base)   ; chezstro-pfu.5: .env
          ;; chezstro-r4d.7
          (let ([url (browse-address host port base)])
            (when (alist-ref options 'hotkeys #f)
              (printf "  press o + enter to open the browser, r to rebuild, q to quit~a\n"
                      (if (foreground-terminal?) "" " (once in the foreground)"))   ; chezstro-e11
              (start-hotkeys!
                (list (cons #\o (lambda () (browse-url url)))
                      (cons #\r (lambda () (with-mutex render-lock (rebuild!))))
                      (cons #\q (lambda () (log-line (current-output-port) "  bye\n") (flush-output-port (current-output-port)) (c-exit 0)))
                      (cons #\h (lambda () (log-line (current-output-port) "  o: open ~a   r: rebuild now   q: quit\n" url) (flush-output-port (current-output-port)))))))
            (when (alist-ref options 'open #f) (browse-url url)))
          (newline)
          (flush-output-port (current-output-port))))))
  )
