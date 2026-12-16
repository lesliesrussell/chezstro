#!chezscheme
;; chezstro-jvb
;; String, path and filesystem helpers shared by every chezstro module.
(library (chezstro util)
  (export mime-type  ; chezstro-pfu.1
          output-lock log-line unique-suffix  ; chezstro-pfu.7.1
          string-prefix? string-suffix? string-index string-index-from
          string-contains string-split string-join string-trim string-trim-left
          string-trim-right string-replace-all string-blank? string-downcase*
          path-join path-split-segments mkdir-p directory-walk
          directory-walk/no-links  ; chezstro-r4d.8
          read-file-string write-file-string read-file-bytes write-file-bytes
          copy-file copy-directory remove-tree file-mtime
          alist-ref alist-ref* condition->string slugify
          percent-decode)  ; chezstro-xm6
  (import (chezscheme))

  (define (string-prefix? pre s)
    (let ([n (string-length pre)])
      (and (<= n (string-length s)) (string=? pre (substring s 0 n)))))

  (define (string-suffix? suf s)
    (let ([n (string-length suf)] [m (string-length s)])
      (and (<= n m) (string=? suf (substring s (- m n) m)))))

  (define (string-index-from s ch start)
    (let ([n (string-length s)])
      (let loop ([i start])
        (cond [(>= i n) #f]
              [(char=? (string-ref s i) ch) i]
              [else (loop (+ i 1))]))))

  (define (string-index s ch) (string-index-from s ch 0))

  ;; Index of the first occurrence of needle in s at or after start, or #f.
  (define string-contains
    (case-lambda
      [(s needle) (string-contains s needle 0)]
      [(s needle start)
       (let ([n (string-length s)] [m (string-length needle)])
         (let loop ([i start])
           (cond [(> (+ i m) n) #f]
                 [(string=? needle (substring s i (+ i m))) i]
                 [else (loop (+ i 1))])))]))

  ;; Split on a character (keeps empty fields).
  (define (string-split s ch)
    (let loop ([start 0] [acc '()])
      (let ([i (string-index-from s ch start)])
        (if i
            (loop (+ i 1) (cons (substring s start i) acc))
            (reverse (cons (substring s start (string-length s)) acc))))))

  (define (string-join strs sep)
    (if (null? strs)
        ""
        (apply string-append
               (car strs)
               (let loop ([l (cdr strs)])
                 (if (null? l) '() (cons sep (cons (car l) (loop (cdr l)))))))))

  (define (string-trim-left s)
    (let ([n (string-length s)])
      (let loop ([i 0])
        (if (and (< i n) (char-whitespace? (string-ref s i)))
            (loop (+ i 1))
            (substring s i n)))))

  (define (string-trim-right s)
    (let loop ([i (string-length s)])
      (if (and (> i 0) (char-whitespace? (string-ref s (- i 1))))
          (loop (- i 1))
          (substring s 0 i))))

  (define (string-trim s) (string-trim-left (string-trim-right s)))

  (define (string-blank? s) (string=? (string-trim s) ""))

  (define (string-downcase* s) (string-downcase s))

  (define (string-replace-all s from to)
    (let ([m (string-length from)])
      (if (= m 0)
          s
          (let-values ([(out get) (open-string-output-port)])
            (let loop ([start 0])
              (let ([i (string-contains s from start)])
                (if i
                    (begin (put-string out s start (- i start))
                           (put-string out to)
                           (loop (+ i m)))
                    (begin (put-string out s start (- (string-length s) start))
                           (get)))))))))

  (define (slugify s)
    ;; Runs of non-alphanumerics collapse to one dash; no leading/trailing dash.
    (let loop ([cs (string->list (string-downcase s))] [acc '()] [pending-dash? #f])
      (cond
        [(null? cs) (list->string (reverse acc))]
        [(or (char-alphabetic? (car cs)) (char-numeric? (car cs)))
         (loop (cdr cs)
               (cons (car cs) (if (and pending-dash? (pair? acc)) (cons #\- acc) acc))
               #f)]
        [else (loop (cdr cs) acc #t)])))

  ;; ---------------------------------------------------------------- paths

  (define (path-join . parts)
    (let loop ([parts (filter (lambda (p) (not (string=? p ""))) parts)] [acc ""])
      (cond
        [(null? parts) acc]
        [(string=? acc "") (loop (cdr parts) (car parts))]
        [else
         (let ([a (if (string-suffix? "/" acc) (substring acc 0 (- (string-length acc) 1)) acc)]
               [b (if (string-prefix? "/" (car parts)) (substring (car parts) 1 (string-length (car parts))) (car parts))])
           (loop (cdr parts) (string-append a "/" b)))])))

  (define (path-split-segments p)
    (filter (lambda (s) (not (string=? s ""))) (string-split p #\/)))

  (define (mkdir-p dir)
    (unless (or (string=? dir "") (file-directory? dir))
      (let ([parent (path-parent dir)])
        (unless (or (string=? parent "") (string=? parent dir))
          (mkdir-p parent)))
      ;; chezstro-pfu.7.1: another thread may create it first; that's fine
      (unless (file-directory? dir)
        (guard (c [(file-directory? dir) (void)])
          (mkdir dir)))))

  ;; All regular files under dir, as paths relative to dir, sorted.
  (define (directory-walk dir)
    (define (walk rel)
      (let ([full (if (string=? rel "") dir (path-join dir rel))])
        (apply append
               (map (lambda (name)
                      (let ([r (if (string=? rel "") name (path-join rel name))])
                        (cond
                          [(file-directory? (path-join dir r)) (walk r)]
                          [(file-regular? (path-join dir r)) (list r)]
                          [else '()])))
                    (sort string<? (directory-list full))))))
    (if (file-directory? dir) (walk "") '()))

  ;; chezstro-r4d.8: like directory-walk, but symbolic links (to files or
  ;; directories) are skipped, never followed. -> (values files links)
  (define (directory-walk/no-links dir)
    (let ([links '()])
      (define (walk rel)
        (let ([full (if (string=? rel "") dir (path-join dir rel))])
          (apply append
                 (map (lambda (name)
                        (let* ([r (if (string=? rel "") name (path-join rel name))] [f (path-join dir r)])
                          (cond
                            [(file-symbolic-link? f) (set! links (cons r links)) '()]
                            [(file-directory? f) (walk r)]
                            [(file-regular? f) (list r)]
                            [else '()])))
                      (sort string<? (directory-list full))))))
      (let ([files (if (file-directory? dir) (walk "") '())])
        (values files (reverse links)))))

  (define (read-file-string path)
    (call-with-port (open-file-input-port path (file-options) (buffer-mode block) (make-transcoder (utf-8-codec)))
      get-string-all))

  (define (write-file-string path str)
    (mkdir-p (path-parent path))
    (call-with-port (open-file-output-port path (file-options no-fail) (buffer-mode block) (make-transcoder (utf-8-codec)))
      (lambda (p) (put-string p str))))

  (define (read-file-bytes path)
    (call-with-port (open-file-input-port path)
      (lambda (p) (let ([bv (get-bytevector-all p)]) (if (eof-object? bv) (bytevector) bv)))))

  (define (write-file-bytes path bv)
    (mkdir-p (path-parent path))
    (call-with-port (open-file-output-port path (file-options no-fail))
      (lambda (p) (put-bytevector p bv))))

  (define (copy-file from to) (write-file-bytes to (read-file-bytes from)))

  (define (copy-directory from to)
    (for-each (lambda (rel) (copy-file (path-join from rel) (path-join to rel)))
              (directory-walk from)))

  (define (remove-tree path)
    (cond
      ;; chezstro-r4d.8: a link is removed, never followed
      [(file-symbolic-link? path) (delete-file path)]
      [(file-directory? path)
       (for-each (lambda (name) (remove-tree (path-join path name))) (directory-list path))
       (delete-directory path)]
      [(file-exists? path) (delete-file path)]))

  (define (file-mtime path)
    (let ([t (file-modification-time path)])
      (+ (* (time-second t) 1000000000) (time-nanosecond t))))

  ;; ---------------------------------------------------------------- alists

  (define alist-ref
    (case-lambda
      [(alist key) (alist-ref alist key #f)]
      [(alist key default)
       (let ([p (assoc key alist)]) (if p (cdr p) default))]))

  ;; Nested lookup: (alist-ref* a 'x 'y) == (alist-ref (alist-ref a 'x) 'y)
  (define (alist-ref* alist . keys)
    (let loop ([v alist] [keys keys])
      (cond [(null? keys) v]
            [(list? v) (loop (alist-ref v (car keys)) (cdr keys))]
            [else #f])))

  (define (condition->string c)
    (call-with-string-output-port
      (lambda (p)
        (if (condition? c)
            (display-condition c p)
            (begin (display "non-condition raised: " p) (write c p))))))
    ;; chezstro-xm6: "%C3%A9" -> "é" (invalid UTF-8 leaves s unchanged)
  (define (percent-decode s)
    (let* ([n (string-length s)]
           [hex (lambda (c) (let ([v (char->integer (char-downcase c))])
                              (cond [(<= 48 v 57) (- v 48)] [(<= 97 v 102) (- v 87)] [else #f])))])
      (let loop ([i 0] [bytes '()])
        (cond
          [(>= i n) (guard (c [#t s]) (utf8->string (u8-list->bytevector (reverse bytes))))]
          [(and (char=? (string-ref s i) #\%) (< (+ i 2) n) (hex (string-ref s (+ i 1))) (hex (string-ref s (+ i 2))))
           (loop (+ i 3) (cons (+ (* 16 (hex (string-ref s (+ i 1)))) (hex (string-ref s (+ i 2)))) bytes))]
          [else (loop (+ i 1) (append (reverse (bytevector->u8-list (string->utf8 (string (string-ref s i))))) bytes))]))))
    ;; chezstro-pfu.1: moved from server.sls
  (define mime-types
    '(("html" . "text/html; charset=utf-8") ("htm" . "text/html; charset=utf-8")
      ("css" . "text/css; charset=utf-8") ("js" . "text/javascript; charset=utf-8")
      ("mjs" . "text/javascript; charset=utf-8") ("json" . "application/json")
      ("xml" . "application/xml; charset=utf-8") ("rss" . "application/rss+xml")
      ("txt" . "text/plain; charset=utf-8") ("md" . "text/plain; charset=utf-8")
      ("svg" . "image/svg+xml") ("png" . "image/png") ("jpg" . "image/jpeg")
      ("jpeg" . "image/jpeg") ("gif" . "image/gif") ("webp" . "image/webp")
      ("avif" . "image/avif") ("ico" . "image/x-icon") ("woff" . "font/woff")
      ("woff2" . "font/woff2") ("ttf" . "font/ttf") ("otf" . "font/otf")
      ("pdf" . "application/pdf") ("wasm" . "application/wasm")
      ("mp4" . "video/mp4") ("webm" . "video/webm") ("mp3" . "audio/mpeg")))

  (define (mime-type path)
    (alist-ref mime-types (string-downcase (path-extension path)) "application/octet-stream"))

    ;; chezstro-pfu.7.1
  ;; Pages render on many threads at once: anything chezstro prints goes
  ;; through this lock, so lines never interleave.
  (define output-lock (make-mutex))

  ;; A string no other thread or process gets: for temp file names.
  (define suffix-count 0)
  (define suffix-lock (make-mutex))
  (define (unique-suffix)
    (let ([n (with-mutex suffix-lock (set! suffix-count (+ suffix-count 1)) suffix-count)])
      (format "~a-~a-~a" (get-process-id) (get-thread-id) n)))
  (define (log-line port fmt . args)
    (with-mutex output-lock
      (put-string port (apply format fmt args))
      (flush-output-port port)))
  )
