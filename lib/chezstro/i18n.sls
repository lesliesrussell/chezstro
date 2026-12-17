#!chezscheme
;; chezstro-dx4
;; i18n routing, after Astro's: pages for a locale live under
;; src/pages/<locale>/ and the default locale lives at the root (or under
;; /<default>/ with prefix-default-locale). Config:
;;
;;   (i18n . ((locales "en" "fr" "pt-br")
;;            (default-locale . "en")
;;            (prefix-default-locale . #f)     ; optional
;;            (fallback . (("fr" . "en")))))   ; optional: missing fr pages
;;                                             ; redirect to the en page
(library (chezstro i18n)
  (export i18n-fallback-path   ; chezstro-cgd
          i18n-enabled? i18n-locales i18n-default-locale i18n-prefix-default?
          i18n-fallbacks validate-i18n!
          url-locale strip-locale localize-path)
  (import (chezscheme) (chezstro util) (chezstro context))

  (define (fail fmt . args)
    (raise (condition (make-error) (make-who-condition 'i18n) (make-message-condition (apply format fmt args)))))

  (define (as-string x) (if (symbol? x) (symbol->string x) x))

  (define (raw) (let ([c (current-config)]) (and (list? c) (let ([p (assq 'i18n c)]) (and p (cdr p))))))

  (define (i18n-enabled?) (and (raw) #t))

  (define (i18n-locales)
    (let ([r (raw)]) (if r (map as-string (alist-ref r 'locales '())) '())))

  (define (i18n-default-locale)
    (let ([r (raw)]) (and r (as-string (alist-ref r 'default-locale #f)))))

  (define (i18n-prefix-default?)
    (let ([r (raw)]) (and r (alist-ref r 'prefix-default-locale #f) #t)))

  ;; -> list of (locale . fallback-locale)
  (define (i18n-fallbacks)
    (let ([r (raw)])
      (if r
          (map (lambda (p) (cons (as-string (car p)) (as-string (cdr p)))) (alist-ref r 'fallback '()))
          '())))

  (define (locale-code? s)
    (and (string? s) (> (string-length s) 0)
         (for-all (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\- #\_)))) (string->list s))))

  (define (validate-i18n!)
    (let ([r (raw)])
      (when r
        (unless (and (list? r) (for-all pair? r))
          (fail "i18n must be an alist like ((locales \"en\" \"fr\") (default-locale . \"en\"))"))
        (let ([locs (alist-ref r 'locales #f)] [def (alist-ref r 'default-locale #f)])
          (unless (and (list? locs) (pair? locs) (for-all (lambda (l) (locale-code? (as-string l))) locs))
            (fail "i18n locales must be a non-empty list of codes like \"en\" or \"pt-br\": ~s" locs))
          (let ([locs (map as-string locs)])
            (unless (= (length locs) (length (fold-left (lambda (acc l) (if (member l acc) acc (cons l acc))) '() locs)))
              (fail "i18n locales contains duplicates: ~s" locs))
            (unless (member (as-string def) locs)
              (fail "i18n default-locale ~s must be one of ~s" def locs))
            (let ([fb (alist-ref r 'fallback '())])
              (unless (and (list? fb) (for-all pair? fb))
                (fail "i18n fallback must be an alist like ((\"fr\" . \"en\"))"))
              (for-each (lambda (p)
                          (unless (and (member (as-string (car p)) locs) (member (as-string (cdr p)) locs)
                                       (not (equal? (as-string (car p)) (as-string (cdr p)))))
                            (fail "i18n fallback ~s: both sides must be different configured locales" p)))
                        fb)))))))

  ;; First path segment of a (base-less) URL when it names a configured locale.
  (define (prefix-of url)
    (let* ([segs (path-split-segments url)]
           [first (and (pair? segs) (car segs))]
           [first (and first (if (string-suffix? ".html" first)
                                 (and (null? (cdr segs)) (substring first 0 (- (string-length first) 5)))
                                 first))])
      (and first (member first (i18n-locales)) first)))

  ;; Locale of a base-less URL ("/fr/about/" -> "fr"), or #f without i18n.
  (define (url-locale url)
    (and (i18n-enabled?) (or (prefix-of url) (i18n-default-locale))))

  ;; "/fr/about/" -> "/about/"; "/fr/" -> "/"; unprefixed URLs unchanged.
  (define (strip-locale url)
    (let ([p (and (i18n-enabled?) (prefix-of url))])
      (if (not p)
          url
          (let ([rest (substring url (+ 1 (string-length p)) (string-length url))])
            (cond [(string=? rest "") "/"]
                  [(string=? rest ".html") "/"]
                  [else rest])))))

  ;; ("fr", "/about/") -> "/fr/about/"; the default locale stays unprefixed
  ;; unless prefix-default-locale.
  (define (localize-path locale path)
    (let ([locale (as-string locale)] [path (strip-locale path)])
      (unless (member locale (i18n-locales))
        (fail "unknown locale ~s (configured: ~s)" locale (i18n-locales)))
      (if (and (equal? locale (i18n-default-locale)) (not (i18n-prefix-default?)))
          path
          (string-append "/" locale
                         (cond [(not (string=? path "/")) path]
                               ;; chezstro-hxn: src/pages/fr/index.ss is /fr.html in file format
                               [(file-format?) ".html"]
                               [else "/"])))))

;; chezstro-cgd
  ;; A base-less path in a locale that falls back (/fr/live/) -> the same page
  ;; in the fallback locale (/live/) when has-page? accepts it, else #f.
  ;; A path with an empty segment (/fr//x/) has none: its target would start
  ;; with //, another host to a browser.
  (define (i18n-fallback-path path has-page?)
    (and (i18n-enabled?) (not (string-contains path "//"))
         (let* ([loc (url-locale path)]
                [fb (and loc (prefix-of path) (assoc loc (i18n-fallbacks)))])
           (and fb
                (let ([target (localize-path (cdr fb) (strip-locale path))])
                  (and (not (string=? target path)) (not (string-prefix? "//" target))
                       (has-page? target) target))))))

  (define (file-format?)
    (let* ([c (current-config)] [f (and (list? c) (let ([p (assq 'format c)]) (and p (cdr p))))])
      (and f (string=? (if (symbol? f) (symbol->string f) f) "file"))))
  )
