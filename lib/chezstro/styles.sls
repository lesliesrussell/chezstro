#!chezscheme
;; chezstro-ui2.1
;; Processed stylesheets, as Astro runs imported CSS through Vite:
;;
;;   (head ... (Stylesheet (@ (src "global.css"))))
;;
;; links src/styles/global.css as a content-hashed file in _assets/. Plain
;; CSS is copied as written. Sass (.scss, .sass), a postcss.config in the
;; project, or `@import "tailwindcss"` run it through Node (the process
;; that renders framework islands), with the project's own npm packages.
;; Every sheet in src/styles/ (but _partials) is processed in each build and
;; listed in .chezstro-cache/styles.ss, so pages rendered per request link
;; the build's files without processing them again.
(library (chezstro styles)
  (export expand-stylesheet stylesheet-url reset-stylesheets! prepare-stylesheets!
          stylesheet-manifest-file stylesheet-sources needs-node? tailwind-import? tailwind-v4-import?)
  (import (chezscheme) (chezstro util) (chezstro json) (chezstro context)
          (only (chezstro island-ssr) node-call)
          (only (chezstro request) current-request))

  (define lock (make-mutex))
  ;; src/styles-relative path -> URL, for this build
  (define done (make-hashtable string-hash string=?))
  ;; the last build's list, read by a process that didn't build, and read
  ;; again when a build replaces it: (mtime . alist)
  (define manifest #f)
  (define (reset-stylesheets!) (with-mutex lock (hashtable-clear! done) (set! manifest #f)))

  (define (styles-dir) (path-join (current-root) "src" "styles"))
  (define (stylesheet-manifest-file) (path-join (current-root) ".chezstro-cache" "styles.ss"))

  (define (fail fmt . args)
    (raise (condition (make-error) (make-who-condition 'Stylesheet) (make-message-condition (apply format fmt args)))))

  (define (fnv64 bv)
    (let loop ([i 0] [h #xcbf29ce484222325])
      (if (= i (bytevector-length bv))
          h
          (loop (+ i 1) (logand (* (logxor h (bytevector-u8-ref bv i)) #x100000001b3) #xFFFFFFFFFFFFFFFF)))))
  (define (short-hash s)
    (let ([h (number->string (fnv64 (string->utf8 s)) 36)])
      (string-downcase (substring h 0 (min 8 (string-length h))))))

  (define postcss-configs '("postcss.config.mjs" "postcss.config.js" "postcss.config.cjs"))
  (define (sass? rel) (let ([r (string-downcase rel)]) (or (string-suffix? ".scss" r) (string-suffix? ".sass" r))))
  (define (stylesheet? rel) (or (sass? rel) (string-suffix? ".css" (string-downcase rel))))
  ;; a partial (_x.scss) or a hidden file, in any folder, is never its own sheet
  (define (own-sheet? rel)
    (and (stylesheet? rel)
         (not (exists (lambda (seg) (or (string-prefix? "_" seg) (string-prefix? "." seg))) (path-split-segments rel)))))

  ;; Does processing this sheet need Node?
  (define (needs-node? root rel css)
    (and (or (sass? rel)
             (exists (lambda (n) (file-exists? (path-join root n))) postcss-configs)
             (tailwind-import? css))
         #t))

  ;; @import "tailwindcss", 'tailwindcss' or "tailwindcss/...", with any
  ;; spacing, or a v3 @tailwind directive (Tailwind doesn't expand an
  ;; @import url(...), so that is plain CSS)
  (define (tailwind-import? css)
    (and (tailwind-at css #t) #t))
  ;; Tailwind 4's @import, outside comments: what `chezstro add tailwind` wants
  (define (tailwind-v4-import? css)
    (and (tailwind-at (without-comments css) #f) #t))
  (define (without-comments css)
    (let loop ([from 0] [acc '()])
      (let ([i (string-contains css "/*" from)])
        (if i
            (let ([e (string-contains css "*/" (+ i 2))])
              (loop (if e (+ e 2) (string-length css)) (cons " " (cons (substring css from i) acc))))
            (apply string-append (reverse (cons (substring css from (string-length css)) acc)))))))
  (define (tailwind-at css v3?)
    (let ([n (string-length css)])
      (define (skip-ws i) (if (and (< i n) (char-whitespace? (string-ref css i))) (skip-ws (+ i 1)) i))
      (define (at? i s) (and (<= (+ i (string-length s)) n) (string=? (substring css i (+ i (string-length s))) s)))
      (let loop ([from 0])
        (let ([i (string-contains css "@" from)])
          (and i
               (or (and v3? (at? i "@tailwind") (< (+ i 9) n) (char-whitespace? (string-ref css (+ i 9))))
                   (and (at? i "@import")
                        (let ([j (skip-ws (+ i 7))])
                          (and (< j n) (memv (string-ref css j) '(#\" #\'))
                               (at? (+ j 1) "tailwindcss")
                               (< (+ j 12) n) (memv (string-ref css (+ j 12)) '(#\" #\' #\/)))))
                   (loop (+ i 1))))))))

  (define (node-why rel)
    (cons* 'Stylesheet
           (format "src/styles/~a is processed (Sass, PostCSS or Tailwind) with Node.js, as in Astro" rel)
           ", and install the packages it uses in the project (npm install ...)."))

  ;; rel -> processed CSS
  (define (process-sheet rel file)
    (let ([css (let ([s (read-file-string file)]) (if (string? s) s ""))])
      (if (not (needs-node? (current-root) rel css))
          css
          (let* ([r (node-call (string-append "stylesheet " rel) (node-why rel)
                               (string-append "\"op\":\"css\",\"file\":" (json->string (absolute file))
                                              ",\"root\":" (json->string (absolute (current-root)))))]
                 [out (assq 'css r)] [err (assq 'error r)])
            (cond
              [(and out (string? (cdr out))) (cdr out)]
              [err (fail "~a failed to process:\n  ~a" rel (string-replace-all (format "~a" (cdr err)) "\n" "\n  "))]
              [else (fail "~a: Node's answer had no CSS" rel)])))))

  (define (absolute p) (if (and (> (string-length p) 0) (char=? (string-ref p 0) #\/)) p (path-join (current-directory) p)))

  (define (asset-url name) (path-join (config-ref 'base "/") "_assets" name))

  ;; Process rel now, write it to the output and remember its URL.
  (define (emit! rel)
    (let ([file (path-join (styles-dir) rel)])
      (unless (file-regular? file)
        (fail "no src/styles/~a~a" rel
              (if (file-regular? (path-join (current-root) "public" rel))
                  (format " (public/~a is served as written: link it with (link (@ (rel \"stylesheet\") (href \"/~a\"))))" rel rel)
                  "")))
      (let* ([css (process-sheet rel file)]
             [base (let ([segs (path-split-segments rel)]) (list-ref segs (- (length segs) 1)))]
             ;; a name safe in a URL (a # would start a fragment)
             [stem (let ([s (list->string (map (lambda (c) (if (and (< (char->integer c) 128)
                                                                     (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\_ #\-))))
                                                                c #\-))
                                                 (string->list (path-root base))))])
                     (if (string=? s "") "style" s))]
             [name (string-append "css/" stem "." (short-hash css) ".css")]
             [out (current-out-dir)])
        (when out
          (let ([dest (path-join out "_assets" name)])
            ;; a hashed name never changes content
            (unless (file-exists? dest) (write-file-string dest css))))
        (let ([url (asset-url name)])
          (hashtable-set! done rel url)
          url))))

  (define (from-manifest rel)
    (let* ([f (stylesheet-manifest-file)]
           [m (and (file-regular? f) (file-mtime f))])
      (unless (and manifest (equal? (car manifest) m))
        (set! manifest (cons m (or (and m (guard (c [#t #f])
                                             (let ([x (call-with-input-file f read)]) (and (list? x) x))))
                                   '()))))
      (let ([p (assoc rel (cdr manifest))]) (and p (string? (cdr p)) (cdr p)))))

  ;; "./a//b.css" is "a/b.css", the name the manifest knows it by
  (define (clean-rel src)
    (let* ([segs (filter (lambda (s) (not (string=? s ".")))
                         (path-split-segments (if (symbol? src) (symbol->string src) src)))]
           [rel (string-join segs "/")])
      (when (or (null? segs) (member ".." segs))
        (fail "src must name a file in src/styles/, as (src \"global.css\")"))
      (unless (stylesheet? rel)
        (fail "~a: a stylesheet is a .css, .scss or .sass file" rel))
      (unless (own-sheet? rel)
        (fail "~a is a partial or a hidden file: use it from another sheet (@use, @import)" rel))
      rel))

  ;; -> URL of the processed sheet
  (define (stylesheet-url src)
    (let ([rel (clean-rel src)])
      (with-mutex lock
        (or (hashtable-ref done rel #f)
            ;; a page rendered per request, by a server that didn't build
            (and (current-request) (from-manifest rel))
            (emit! rel)))))

  ;; (Stylesheet (@ (src "global.css") (media "print")))
  (define (expand-stylesheet props)
    (let ([src (let ([p (assq 'src props)]) (and p (cdr p)))])
      (unless (or (string? src) (symbol? src)) (fail "Stylesheet needs (src \"global.css\"), a file in src/styles/"))
      `(link (@ (rel "stylesheet") (href ,(stylesheet-url src))
                ,@(map (lambda (p) (list (car p) (cdr p)))
                       (filter (lambda (p) (not (memq (car p) '(src rel href)))) props))))))

  (define (stylesheet-sources)
    (filter own-sheet? (directory-walk (styles-dir))))

  ;; End of a build: every sheet, used by a prerendered page or not, so the
  ;; server has them all; then the list for it.
  ;; write-manifest? is #f for a build the server won't serve (chezstro check)
  (define (prepare-stylesheets! write-manifest?)
    (let ([rels (stylesheet-sources)])
      (with-mutex lock
        (for-each (lambda (rel) (unless (hashtable-ref done rel #f) (emit! rel))) rels)
        (let ([f (stylesheet-manifest-file)])
          (cond
            [(not write-manifest?) (void)]
            [(null? rels)
             (when (file-exists? f) (delete-file f))]
            [else
             (write-file-string f (format "~s" (map (lambda (rel) (cons rel (hashtable-ref done rel #f))) rels)))])))))

  )
