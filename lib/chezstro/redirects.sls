#!chezscheme
;; chezstro-9ms
;; Redirects from chezstro.config.ss:
;;
;;   (redirects . (("/old" . "/new")
;;                 ("/blog/[slug]" . "/posts/[slug]")          ; dynamic
;;                 ("/go" . ((destination . "https://x.dev") (status . 302)))))
;;
;; Static builds write a meta-refresh page at each source URL; dynamic sources
;; are expanded from the pages actually built under the destination pattern.
;; `chezstro dev` and `preview` answer with real 301/302/307/308 responses.
(library (chezstro redirects)
  (export parse-redirects redirect-source redirect-destination redirect-status encode-path
          match-pattern fill-pattern find-redirect redirect-page)
  (import (chezscheme) (chezstro util) (chezstro html))

  (define-record-type redirect (fields source destination status))

  (define (fail fmt . args)
    (raise (condition (make-error) (make-who-condition 'redirects) (make-message-condition (apply format fmt args)))))

  (define (external? s) (or (string-prefix? "http://" s) (string-prefix? "https://" s)))

  ;; chezstro-33w
  ;; Percent-encode a path: keeps / and RFC 3986 pchars, keeps existing %XX,
  ;; encodes everything else (backslash, spaces, quotes, non-ASCII) as UTF-8.
  (define (encode-path p)
    (let ([n (string-length p)] [hex? (lambda (c) (or (char-numeric? c) (memv (char-downcase c) '(#\a #\b #\c #\d #\e #\f))))])
      (let-values ([(out get) (open-string-output-port)])
        (let loop ([i 0])
          (if (>= i n)
              (get)
              (let ([c (string-ref p i)])
                (cond
                  [(and (char=? c #\%) (< (+ i 2) n) (hex? (string-ref p (+ i 1))) (hex? (string-ref p (+ i 2))))
                   (put-char out c) (loop (+ i 1))]
                  [(and (< (char->integer c) 128)
                        (or (char-alphabetic? c) (char-numeric? c) (memv c (string->list "/-._~!$&'()*+,;=:@"))))
                   (put-char out c) (loop (+ i 1))]
                  [else
                   (for-each (lambda (b) (put-string out (string-append "%" (if (< b 16) "0" "") (string-upcase (number->string b 16)))))
                             (bytevector->u8-list (string->utf8 (string c))))
                   (loop (+ i 1))])))))))

  (define (pattern-params p)
    (filter (lambda (x) x)
            (map (lambda (seg)
                   (cond [(and (string-prefix? "[..." seg) (string-suffix? "]" seg)) (substring seg 4 (- (string-length seg) 1))]
                         [(and (string-prefix? "[" seg) (string-suffix? "]" seg)) (substring seg 1 (- (string-length seg) 1))]
                         [(string-index seg #\[) (fail "~s: params must be whole path segments" p)]
                         [else #f]))
                 (path-split-segments p))))

  ;; -> list of redirect records; validates the config value.
  (define (parse-redirects value)
    (cond
      [(or (not value) (null? value)) '()]
      [(not (and (list? value) (for-all pair? value)))
       (fail "redirects must be an alist of (\"/from\" . \"/to\")")]
      [else
       (map (lambda (entry)
              (let* ([src (car entry)]
                     [spec (cdr entry)]
                     [dest (cond [(string? spec) spec]
                                 [(and (list? spec) (assq 'destination spec)) (cdr (assq 'destination spec))]
                                 [else (fail "redirect for ~s needs a destination" src)])]
                     [status (if (and (list? spec) (assq 'status spec)) (cdr (assq 'status spec)) 301)])
                (unless (and (string? src) (string-prefix? "/" src))
                  (fail "redirect source ~s must be a path starting with /" src))
                (unless (string? dest) (fail "redirect destination for ~s must be a string" src))
                (unless (or (external? dest) (and (string-prefix? "/" dest) (not (string-prefix? "//" dest))
                                                  (not (string-index dest #\\))))
                  (fail "redirect destination ~s must be a /path or an http(s):// URL" dest))
                (unless (memv status '(301 302 303 307 308))
                  (fail "redirect status for ~s must be a 3xx code" src))
                (when (exists (lambda (s) (member s '("." ".."))) (path-split-segments src))
                  (fail "redirect source ~s may not contain . or .." src))
                (let ([missing (filter (lambda (p) (not (member p (if (external? dest) '() (pattern-params dest)))))
                                       (pattern-params src))])
                  (unless (null? missing)
                    (fail "redirect ~s -> ~s: destination lacks param(s) ~a" src dest (string-join missing ", "))))
                (make-redirect src dest status)))
            value)]))

  ;; chezstro-kjq: a . or .. segment, as the browser reads one (%2e too)
  (define (dot-segment? s)
    (member (string-replace-all (string-replace-all s "%2e" ".") "%2E" ".") '("." "..")))

  ;; Match a URL path against a pattern; -> alist of (name . value) or #f.
  ;; chezstro-kjq: a . or .. is never captured (it would lead the
  ;; destination out of itself)
  (define (match-pattern pattern path)
    (let loop ([ps (path-split-segments pattern)] [ss (path-split-segments path)] [acc '()])
      (cond
        [(null? ps) (and (null? ss) (reverse acc))]
        [(and (string-prefix? "[..." (car ps)) (string-suffix? "]" (car ps)))
         (and (null? (cdr ps))
              (not (exists dot-segment? ss))   ; chezstro-kjq
              (reverse (cons (cons (substring (car ps) 4 (- (string-length (car ps)) 1)) (string-join ss "/")) acc)))]
        [(null? ss) #f]
        [(and (string-prefix? "[" (car ps)) (string-suffix? "]" (car ps)) (not (dot-segment? (car ss))))   ; chezstro-kjq
         (loop (cdr ps) (cdr ss) (cons (cons (substring (car ps) 1 (- (string-length (car ps)) 1)) (car ss)) acc))]
        [(string=? (car ps) (car ss)) (loop (cdr ps) (cdr ss) acc)]
        [else #f])))

;; chezstro-zeh
  ;; A capture is decoded text (paths are matched decoded): its % is a
  ;; character, so /b/%2541 -> /p/%2541, the page "%41", not "A"
  (define (encode-capture v) (encode-path (string-replace-all v "%" "%25")))

  ;; Substitute params into a pattern, keeping its trailing-slash style.
  (define (fill-pattern pattern params)
    (if (external? pattern)
        pattern
        (let* ([segs (filter (lambda (s) (not (string=? s "")))
                             (map (lambda (seg)
                                    (cond
                                      ;; chezstro-xm6: only captured values are encoded;
                                      ;; the pattern's own text (? and #) is kept
                                      [(and (string-prefix? "[..." seg) (string-suffix? "]" seg))
                                       (encode-capture (or (alist-ref params (substring seg 4 (- (string-length seg) 1))) ""))]   ; chezstro-zeh
                                      [(and (string-prefix? "[" seg) (string-suffix? "]" seg))
                                       (encode-capture (or (alist-ref params (substring seg 1 (- (string-length seg) 1))) ""))]   ; chezstro-zeh
                                      [else seg]))
                                  (path-split-segments pattern)))]
               [p (string-append "/" (string-join segs "/"))])
          (if (and (string-suffix? "/" pattern) (not (string=? p "/"))) (string-append p "/") p))))

  ;; For the dev/preview server: (values destination status) or (values #f #f).
  ;; Trailing slashes are ignored when matching.
  (define (find-redirect redirects path)
    (let loop ([rs redirects])
      (if (null? rs)
          (values #f #f)
          (let ([m (match-pattern (redirect-source (car rs)) path)])
            (if m
                (values (fill-pattern (redirect-destination (car rs)) m) (redirect-status (car rs)))
                (loop (cdr rs)))))))

  ;; The static HTML stand-in for a redirect.
  (define (redirect-page from to canonical)
    (sxml->html
      `(html (@ (lang "en"))
         (head (meta (@ (charset "utf-8")))
               (title ,(string-append "Redirecting to: " to))
               (meta (@ (http-equiv "refresh") (content ,(string-append "0;url=" to))))
               (meta (@ (name "robots") (content "noindex")))
               (link (@ (rel "canonical") (href ,canonical))))
         (body (a (@ (href ,to)) "Redirecting from " (code ,from) " to " (code ,to))))))
  )
