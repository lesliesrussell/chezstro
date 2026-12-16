#!chezscheme
;; chezstro-2tg.5
;; Fonts, like Astro's fonts API: declared once in the config, served from
;; the site itself (never from a font CDN at view time), used through a CSS
;; variable.
;;
;;   (fonts . (((name . "Inter") (css-variable . "--font-inter")
;;              (provider . google) (weights 400 700) (styles normal italic)
;;              (subsets latin) (fallbacks "system-ui" "sans-serif"))
;;             ((name . "Brand") (css-variable . "--font-brand") (provider . local)
;;              (src ((path . "src/fonts/Brand.woff2") (weight . 400))
;;                   ((path . "src/fonts/Brand-Bold.woff2") (weight . 700))))))
;;
;; In a page's head, (Font (@ (css-variable "--font-inter") (preload #t)))
;; writes the @font-face rules, the variable and preload links. Google files
;; are fetched once with curl and kept in .chezstro-cache/fonts/.
(library (chezstro fonts)
  (export expand-font reset-fonts! font-cache-dir parse-google-css google-css-url prepare-fonts! font-source-files)
  (import (chezscheme) (chezstro util) (chezstro context) (chezstro json))

  (define lock (make-mutex))
  (define emitted (make-hashtable string-hash string=?))   ; asset name -> #t, per build
  (define (reset-fonts!) (with-mutex lock (hashtable-clear! emitted)))

  (define (font-cache-dir) (path-join (current-root) ".chezstro-cache" "fonts"))

  (define (fnv64 bv)
    (let loop ([i 0] [h #xcbf29ce484222325])
      (if (= i (bytevector-length bv))
          h
          (loop (+ i 1) (logand (* (logxor h (bytevector-u8-ref bv i)) #x100000001b3) #xFFFFFFFFFFFFFFFF)))))
  (define (short-hash bv)
    (let ([s (number->string (fnv64 bv) 36)]) (string-downcase (substring s 0 (min 8 (string-length s))))))

  (define (to-string x) (cond [(string? x) x] [(symbol? x) (symbol->string x)] [(number? x) (number->string x)] [else (format "~a" x)]))
  (define field
    (case-lambda
      [(e k) (field e k #f)]
      [(e k default) (let ([p (assq k e)]) (if p (cdr p) default))]))

  (define (fail fmt . args) (error 'fonts (apply format fmt args)))

  (define (string-contains-from s sub start)
    (let ([n (string-length s)] [m (string-length sub)])
      (let loop ([i start])
        (cond [(> (+ i m) n) #f]
              [(string=? (substring s i (+ i m)) sub) i]
              [else (loop (+ i 1))]))))
  (define (list-field e k default)
    (let ([p (assq k e)]) (if p (if (list? (cdr p)) (cdr p) (list (cdr p))) default)))

  ;; ------------------------------------------------------------ config

  (define (font-entries)
    (let ([fs (config-ref 'fonts '())])
      (unless (and (list? fs) (for-all (lambda (e) (and (list? e) (for-all pair? e))) fs))
        (fail "fonts must be a list of alists like ((name . \"Inter\") (css-variable . \"--font-inter\") (provider . google))"))
      fs))

  (define (entry-for var)
    (or (find (lambda (e) (let ([v (field e 'css-variable)]) (and v (equal? (to-string v) var)))) (font-entries))
        (fail "no font with css-variable ~s in the config's fonts (there are: ~a)" var
              (let ([vs (map (lambda (e) (to-string (field e 'css-variable "?"))) (font-entries))])
                (if (null? vs) "none" (string-join vs ", "))))))

  ;; ------------------------------------------------------------ faces

  ;; a face: (style weight unicode-range-or-#f file format subset-or-#f)
  (define (face-style f) (list-ref f 0))
  (define (face-weight f) (list-ref f 1))
  (define (face-range f) (list-ref f 2))
  (define (face-file f) (list-ref f 3))
  (define (face-format f) (list-ref f 4))
  (define (face-subset f) (list-ref f 5))

  (define (format-of path)
    (cond [(string-suffix? ".woff2" path) "woff2"] [(string-suffix? ".woff" path) "woff"]
          [(string-suffix? ".ttf" path) "truetype"] [(string-suffix? ".otf" path) "opentype"]
          [else (fail "font ~a: use .woff2, .woff, .ttf or .otf" path)]))

  (define (local-faces e)
    (let ([srcs (field e 'src '())])
      (when (null? srcs) (fail "font ~a: a local font needs (src ((path . \"src/fonts/x.woff2\") (weight . 400)) ...)" (field e 'name)))
      (map (lambda (s)
             (let* ([s (if (string? s) `((path . ,s)) s)]
                    [path (field s 'path)])
               (unless (string? path) (fail "font ~a: each src needs a path" (field e 'name)))
               (let ([file (path-join (current-root) path)])
                 (unless (file-regular? file) (fail "font ~a: no file ~a" (field e 'name) path))
                 (let ([style (to-string (field s 'style "normal"))] [weight (to-string (field s 'weight 400))] [range (field s 'unicode-range #f)])
                   (unless (member style '("normal" "italic" "oblique")) (fail "font ~a: style must be normal, italic or oblique" (field e 'name)))
                   (unless (for-all (lambda (c) (or (char-numeric? c) (char=? c #\space))) (string->list weight)) (fail "font ~a: weight must be a number like 400, or a range like \"100 900\"" (field e 'name)))
                   (unless (or (not range) (and (string? range) (for-all (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\+ #\- #\, #\space #\?)))) (string->list range))))
                     (fail "font ~a: unicode-range must look like \"U+0000-00FF, U+0131\"" (field e 'name)))
                 (list style weight range
                       file (format-of path) #f)))))
           srcs)))

  ;; --- google

  (define user-agent   ; Google sends woff2 only to browsers it knows
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36")

  (define (google-css-url e)
    (let* ([name (to-string (field e 'name))]
           [_ (unless (and (> (string-length name) 0)
                           (for-all (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (char=? c #\space))) (string->list name)))
                (fail "font ~s: Google font names are letters, digits and spaces" name))]
           [weights (sort < (map (lambda (w) (if (number? w) w (string->number (to-string w)))) (list-field e 'weights '(400))))]
           [styles (map to-string (list-field e 'styles '(normal)))]
           [italic? (member "italic" styles)] [normal? (member "normal" styles)])
      (unless (for-all (lambda (w) (and (integer? w) (<= 1 w 1000))) weights)
        (fail "font ~a: weights are numbers like 400" name))
      (string-append
        "https://fonts.googleapis.com/css2?family="
        (string-replace-all name " " "+")
        ":ital,wght@"
        (string-join (append (if normal? (map (lambda (w) (format "0,~a" w)) weights) '())
                             (if italic? (map (lambda (w) (format "1,~a" w)) weights) '()))
                     ";")
        "&display=" (font-display e))))

  (define (font-display e)
    (let ([d (to-string (field e 'display "swap"))])
      (unless (member d '("auto" "block" "swap" "fallback" "optional"))
        (fail "font ~a: display must be auto, block, swap, fallback or optional" (field e 'name)))
      d))

  (define (shell-quote s) (string-append "'" (string-replace-all s "'" "'\\''") "'"))

  ;; ok?: bytevector -> #t when the body is what was asked for (a proxy or
  ;; captive portal can answer 200 with an HTML page)
  (define (curl-to url file ok?)
    (unless (zero? (system "command -v curl >/dev/null 2>&1"))
      (fail "fonts from Google are downloaded with curl, which isn't on PATH"))
    (mkdir-p (font-cache-dir))
    (let ([tmp (format "~a.~a.tmp" file (unique-suffix))])
      (unless (zero? (system (format "curl -fsSL --proto =https --max-time 30 -A ~a -o ~a -- ~a 2>/dev/null"
                                     (shell-quote user-agent) (shell-quote tmp) (shell-quote url))))
        (when (file-exists? tmp) (delete-file tmp))
        (fail "couldn't download ~a (offline, or the font, weight or style doesn't exist on Google Fonts)" url))
      (unless (ok? (read-file-bytes tmp))
        (delete-file tmp)
        (fail "~a didn't answer with a font (a proxy or login page in the way?); nothing was cached" url))
      ;; another process may have fetched it at the same time: either copy is fine
      (guard (c [#t (unless (file-exists? file) (raise c))]) (rename-file tmp file))
      (when (file-exists? tmp) (delete-file tmp))))

  (define (starts-with? bv prefix)
    (and (>= (bytevector-length bv) (string-length prefix))
         (let loop ([i 0]) (or (= i (string-length prefix))
                               (and (= (bytevector-u8-ref bv i) (char->integer (string-ref prefix i))) (loop (+ i 1)))))))
  (define (css-ok? bv) (and (string-contains (utf8->string bv) "@font-face") #t))
  (define (woff2-ok? bv) (starts-with? bv "wOF2"))

  ;; cached by URL: once downloaded, builds work offline. Delete
  ;; .chezstro-cache/fonts/ to fetch again.
  (define (cached url ext ok?)
    (let ([file (path-join (font-cache-dir) (string-append (short-hash (string->utf8 url)) ext))])
      (unless (file-exists? file) (curl-to url file ok?))
      file))

  ;; the css2 response -> ((subset style weight url range) ...)
  (define (parse-google-css css)
    (let loop ([i 0] [subset #f] [acc '()])
      (let ([c (string-contains-from css "/*" i)] [b (string-contains-from css "@font-face" i)])
        (cond
          [(and c (or (not b) (< c b)))
           (let ([end (string-contains-from css "*/" c)])
             (loop (if end (+ end 2) (string-length css))
                   (and end (string-trim (substring css (+ c 2) end)))
                   acc))]
          [b
           (let* ([open (string-index-from css #\{ b)] [close (and open (string-index-from css #\} open))])
             (if (not close)
                 (reverse acc)
                 (let* ([body (substring css (+ open 1) close)]
                        [prop (lambda (name)
                                (let ([k (string-contains body (string-append name ":"))])
                                  (and k (let ([semi (or (string-index-from body #\; k) (string-length body))])
                                           (string-trim (substring body (+ k (string-length name) 1) semi))))))]
                        [src (prop "src")]
                        [url (and src (let ([u (string-contains src "url(")])
                                        (and u (let ([e (string-index-from src #\) u)])
                                                 (and e (string-trim (substring src (+ u 4) e)))))))])
                   (loop (+ close 1) subset
                         (if url
                             (cons (list subset (or (prop "font-style") "normal") (or (prop "font-weight") "400") url (prop "unicode-range")) acc)
                             acc)))))]
          [else (reverse acc)]))))

  (define (google-faces e)
    (let* ([subsets (map to-string (list-field e 'subsets '(latin)))]
           [css (read-file-string (cached (google-css-url e) ".css" css-ok?))]
           [faces (filter (lambda (f) (or (not (car f)) (member (car f) subsets))) (parse-google-css (if (string? css) css "")))])
      (when (null? faces)
        (fail "font ~a: Google Fonts has none of the subsets ~a" (field e 'name) (string-join subsets ", ")))
      (map (lambda (f)
             (begin
               (unless (string-prefix? "https://" (list-ref f 3)) (fail "font ~a: Google's CSS names a file that isn't https: ~a" (field e 'name) (list-ref f 3)))
               (list (cadr f) (caddr f) (list-ref f 4) (cached (list-ref f 3) ".woff2" woff2-ok?) "woff2" (car f))))
           faces)))

  (define (provider-of e) (let ([p (field e 'provider 'local)]) (if (string? p) (string->symbol p) p)))
  (define (faces-of e)
    (case (provider-of e)
      [(local) (local-faces e)]
      [(google) (google-faces e)]
      [else (fail "font ~a: provider must be google or local" (field e 'name))]))

  ;; ------------------------------------------------------------ output

  ;; content hash per file, memoized by path and mtime
  (define hashes (make-hashtable string-hash string=?))
  (define (file-hash file)
    (let* ([t (file-modification-time file)]
           [key (format "~a|~a|~a" file (time-second t) (time-nanosecond t))])
      (or (with-mutex lock (hashtable-ref hashes key #f))
          (let ([h (short-hash (read-file-bytes file))])
            (with-mutex lock (hashtable-set! hashes key h))
            h))))

  (define (asset-name e f)
    (let ([stem (list->string (map (lambda (c) (if (or (char-alphabetic? c) (char-numeric? c)) (char-downcase c) #\-))
                                   (string->list (to-string (field e 'name)))))])
      ;; named by content: one file serving several weights (a variable
      ;; font) is written and preloaded once
      (format "~a.~a.~a" stem
              (file-hash (face-file f))
              (let ([fm (face-format f)]) (cond [(string=? fm "truetype") "ttf"] [(string=? fm "opentype") "otf"] [else fm])))))

  (define (emit! e f)
    (let ([name (asset-name e f)])
      (with-mutex lock
        (unless (hashtable-ref emitted name #f)
          (let ([out (current-out-dir)])
            ;; a hashed name never changes content: a server whose files are
            ;; already in place (or read only) leaves them
            (when (and out (not (file-exists? (path-join out "_assets" name))))
              (copy-file (face-file f) (path-join out "_assets" name))))
          (hashtable-set! emitted name #t)))
      (path-join (config-ref 'base "/") "_assets" name)))

  (define (css-string s)
    (string-append "\"" (string-replace-all (string-replace-all (string-replace-all s "\\" "\\\\") "\"" "\\\"") "\n" "\\A ") "\""))

  ;; local font files, relative to the root, for the standalone bundle
  (define (font-source-files)
    (apply append
      (map (lambda (e)
             (if (eq? (provider-of e) 'local)
                 (filter string? (map (lambda (s) (if (string? s) s (field s 'path))) (field e 'src '())))
                 '()))
           (font-entries))))

  ;; Every configured font fetched and written at build time, so a server
  ;; rendering pages on demand never downloads (and works offline).
  (define (prepare-fonts!)
    (for-each (lambda (e) (for-each (lambda (f) (emit! e f)) (faces-of e))) (font-entries)))

  ;; (Font (@ (css-variable "--font-x") (preload #t))) -> SXML nodes
  (define (expand-font props)
    (let* ([var (let ([v (field props 'css-variable)]) (and v (to-string v)))]
           [_ (unless (and var (string-prefix? "--" var)
                           (for-all (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\- #\_)))) (string->list var)))
                (fail "Font needs (css-variable \"--font-name\")"))]
           [e (entry-for var)]
           [family (to-string (field e 'name))]
           [display (font-display e)]
           [faces (faces-of e)]
           [urls (map (lambda (f) (emit! e f)) faces)]
           [rules (map (lambda (f url)
                         (string-append
                           "@font-face{font-family:" (css-string family)
                           ";font-style:" (face-style f) ";font-weight:" (face-weight f)
                           ";font-display:" display
                           ";src:url(" (css-string url) ") format(\"" (face-format f) "\")"
                           (if (face-range f) (string-append ";unicode-range:" (face-range f)) "")
                           "}"))
                       faces urls)]
           [stack (string-join (cons (css-string family)
                                     (map (lambda (x) (let ([s (to-string x)])
                                                        ;; generic families stay bare
                                                        (if (member s '("serif" "sans-serif" "monospace" "cursive" "fantasy" "system-ui" "ui-serif" "ui-sans-serif" "ui-monospace" "ui-rounded" "emoji" "math"))
                                                            s (css-string s))))
                                          (list-field e 'fallbacks '("sans-serif"))))
                               ", ")]
           [preload (field props 'preload #f)]
           ;; preload the first subset's faces (the others load as text needs them)
           [first-subset (and (eq? (provider-of e) 'google) (to-string (car (list-field e 'subsets '(latin)))))]
           [pre (if preload
                    (let loop ([fus (filter (lambda (fu) (equal? (face-subset (car fu)) first-subset)) (map cons faces urls))] [seen '()])
                      (cond [(null? fus) '()]
                            [(member (cdar fus) seen) (loop (cdr fus) seen)]
                            [else (cons (car fus) (loop (cdr fus) (cons (cdar fus) seen)))]))
                    '())])
      (append
        (map (lambda (fu)
               `(link (@ (rel "preload") (href ,(cdr fu)) (as "font")
                         (type ,(let ([fm (face-format (car fu))]) (cond [(string=? fm "truetype") "font/ttf"] [(string=? fm "opentype") "font/otf"] [else (string-append "font/" fm)])))
                         (crossorigin ""))))
             pre)
        ;; the family names come from the config: no </style> inside
        (list `(style (*raw* ,(string-replace-all (string-append (string-join rules "\n") "\n:root{" var ":" stack "}") "</" "<\\/")))))))
  )
