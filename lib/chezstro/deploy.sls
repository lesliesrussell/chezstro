#!chezscheme
;; chezstro-r4d.5
;; Host configuration for static deploys, chosen with (deploy . netlify) or
;; (deploy . (netlify vercel)) in chezstro.config.ss:
;;
;;   netlify     _redirects (forced, so they beat the meta-refresh pages) + _headers
;;   cloudflare  _redirects + _headers (Cloudflare Pages)
;;   vercel      vercel.json: redirects, headers, trailingSlash / cleanUrls
;;
;; Every target marks the hashed images in _assets/ as immutable.
(library (chezstro deploy)
  (export deploy-targets deploy-files host-pattern)
  (import (chezscheme) (chezstro util) (chezstro json) (chezstro redirects))

  (define known '(netlify cloudflare vercel))

  (define (fail fmt . args)
    (raise (condition (make-error) (make-who-condition 'deploy) (make-message-condition (apply format fmt args)))))

  ;; The config value as a list of target symbols.
  (define (deploy-targets value)
    (let ([ts (cond [(not value) '()]
                    [(symbol? value) (list value)]
                    [(string? value) (list (string->symbol value))]
                    [(list? value) (map (lambda (v) (if (string? v) (string->symbol v) v)) value)]
                    [else (fail "deploy must be one of ~a, or a list of them" known)])])
      (for-each (lambda (t)
                  (unless (memq t known)
                    (fail "unknown deploy target ~s; use ~a" t (string-join (map symbol->string known) ", "))))
                ts)
      ts))

  (define (external? s) (or (string-prefix? "http://" s) (string-prefix? "https://" s)))

  (define (with-base base p)
    (if (or (string=? base "/") (external? p))
        p
        (let ([b (if (string-suffix? "/" base) (substring base 0 (- (string-length base) 1)) base)])
          (string-append b p))))

  ;; A chezstro pattern in a host's syntax. style: 'netlify (":x", "*" and
  ;; ":splat") or 'vercel (":x", ":x*"). Literal segments are percent-encoded.
  (define (host-pattern pattern style source?)
    (if (external? pattern)
        pattern
        (let* ([cut (let ([q (string-index pattern #\?)] [h (string-index pattern #\#)])
                      (cond [(and q h) (min q h)] [else (or q h)]))]
               [path (if cut (substring pattern 0 cut) pattern)]
               [tail (if cut (substring pattern cut (string-length pattern)) "")]
               [segs (map (lambda (seg)
                            (cond
                              [(and (string-prefix? "[..." seg) (string-suffix? "]" seg))
                               (let ([name (substring seg 4 (- (string-length seg) 1))])
                                 (if (eq? style 'vercel)
                                     (string-append ":" name "*")
                                     (if source? "*" ":splat")))]
                              [(and (string-prefix? "[" seg) (string-suffix? "]" seg))
                               (string-append ":" (substring seg 1 (- (string-length seg) 1)))]
                              [else (encode-path seg)]))
                          (path-split-segments path))]
               [p (string-append "/" (string-join segs "/"))])
          (string-append (if (and (string-suffix? "/" path) (not (string=? p "/"))) (string-append p "/") p)
                         tail))))

  ;; Source variants: hosts differ on whether "/a" matches "/a/", so
  ;; non-wildcard sources are listed with and without the slash.
  (define (source-variants src)
    (cond [(or (string=? src "/") (string-suffix? "*" src) (string-index src #\?)) (list src)]
          [(string-suffix? "/" src) (list src (substring src 0 (- (string-length src) 1)))]
          [else (list src (string-append src "/"))]))

  (define immutable-cache "public, max-age=31536000, immutable")

  (define (redirects-file redirects base force?)
    (apply string-append
      "# chezstro: generated from the redirects in chezstro.config.ss\n"
      (map (lambda (r)
             (let ([src (with-base base (host-pattern (redirect-source r) 'netlify #t))]
                   [dest (with-base base (host-pattern (redirect-destination r) 'netlify #f))]
                   [status (string-append (number->string (redirect-status r)) (if force? "!" ""))])
               (apply string-append
                      (map (lambda (s) (string-append s " " dest " " status "\n")) (source-variants src)))))
           redirects)))

  (define (headers-file base)
    (string-append "# chezstro: hashed images never change\n"
                   (with-base base "/_assets/*") "\n"
                   "  Cache-Control: " immutable-cache "\n"))

  (define (vercel-json redirects base fmt)
    (string-append
      (json->string
        `((redirects . ,(list->vector
                          (apply append
                            (map (lambda (r)
                                   (map (lambda (src)
                                          `((source . ,src)
                                            (destination . ,(with-base base (host-pattern (redirect-destination r) 'vercel #f)))
                                            (statusCode . ,(redirect-status r))))
                                        (source-variants (with-base base (host-pattern (redirect-source r) 'vercel #t)))))
                                 redirects))))
          (headers . #(((source . ,(with-base base "/_assets/(.*)"))
                        (headers . #(((key . "Cache-Control") (value . ,immutable-cache)))))))
          ,(if (eq? fmt 'file) '(cleanUrls . #t) '(trailingSlash . #t))))
      "\n"))

  ;; -> alist of (output-relative-path . contents). existing: procedure
  ;; giving the contents of a file already in the output (from public/) or #f;
  ;; our rules go after the user's own, so theirs match first.
  (define (deploy-files targets redirects base fmt existing)
    (define (merged name text)
      (let ([mine (existing name)])
        (cons name (if mine (string-append mine (if (string-suffix? "\n" mine) "" "\n") text) text))))
    (let ([out '()])
      (define (add! f) (unless (assoc (car f) out) (set! out (cons f out))))
      (for-each
        (lambda (t)
          (case t
            [(netlify cloudflare)
             (add! (merged "_redirects" (redirects-file redirects base (eq? t 'netlify))))
             (add! (merged "_headers" (headers-file base)))]
            [(vercel)
             (when (existing "vercel.json")
               (fail "public/vercel.json exists; remove it or drop vercel from deploy (chezstro writes its own)"))
             (add! (cons "vercel.json" (vercel-json redirects base fmt)))]))
        targets)
      (when (and (memq 'netlify targets) (memq 'cloudflare targets))
        (fail "netlify and cloudflare both write _redirects; deploy to one of them per build"))
      (reverse out))))
