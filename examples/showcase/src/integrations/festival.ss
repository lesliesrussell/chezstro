;; chezstro-i45
;; The site's own integration: one file, every hook.
(integration "festival"
  ;; config: SLAMBANG_NO_CSP=1 drops the policy, to try the client router in
  ;; a build (a <meta> policy makes it load pages normally)
  'config (lambda (c)
            (if (getenv "SLAMBANG_NO_CSP")
                (filter (lambda (p) (not (eq? (car p) 'csp))) c)
                c))
  'build-start (lambda (out-dir) (printf "  ✶ festival: building into ~a\n" out-dir))
  ;; Markdown: every "SLAMBANG" in body text gets the logo's two colours
  'transform-markdown
  (lambda (nodes)
    (let walk ([n nodes])
      (cond
        [(string? n)
         (let ([i (string-contains n "SLAMBANG")])
           (if i
               `(span ,(substring n 0 i)
                      (span (@ (class "font-bold")) "SLAM" (span (@ (class "text-hot")) "BANG"))
                      ,(walk (substring n (+ i 8) (string-length n))))
               n))]
        [(and (pair? n) (memq (car n) '(code pre raw @))) n]
        [(pair? n) (cons (if (symbol? (car n)) (car n) (walk (car n))) (map walk (cdr n)))]
        [else n])))
  ;; every built page: a greeting for anyone who views the source
  'transform-html
  (lambda (html url)
    (string-append html "\n<!-- ✶ SLAMBANG 2027 · " url " · built with chezstro ✶ -->\n"))
  ;; after the build: a plain-text lineup next to the pages
  'build-done
  (lambda (out-dir pages)
    (write-file-string
      (path-join out-dir "lineup.txt")
      (apply string-append
             "SLAMBANG 2027 — the lineup\n\n"
             (map (lambda (a) (format "~a (~a, ~a)\n" (entry-ref a 'name) (entry-ref a 'genre) (entry-ref a 'day)))
                  (sort-by 'name (get-collection "artists")))))
    (printf "  ✶ festival: ~a pages, and lineup.txt\n" (length pages)))
  ;; dev only: the toolbar app below asks this for its numbers
  'dev-request
  (lambda (method path)
    (and (string=? path "/__festival")
         (let* ([sets (get-collection "sets")]
                [count-day (lambda (d) (length (filter (lambda (s) (string=? (entry-ref s 'day) d)) sets)))])
           (list 200 "application/json"
                 (json->string
                   `((acts . ,(length (get-collection "artists")))
                     (drafts . ,(length (filter entry-draft? (get-collection "artists"))))
                     (sets . ,(list->vector
                                (map (lambda (d) `((day . ,d) (count . ,(count-day d))))
                                     '("friday" "saturday" "sunday"))))))))))
  'dev-toolbar-app
  '((id . "festival")
    (name . "Festival")
    (icon . "<svg viewBox='0 0 16 16' fill='currentColor'><path d='M9 0 3 9h4l-1 7 7-10H9z'/></svg>")
    (entry . "src/toolbar/lineup/app.js")))
