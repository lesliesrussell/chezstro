#!chezscheme
;; chezstro-ui2.1
;; Processed stylesheets and scripts, as Astro runs imported CSS and
;; <script>s through Vite:
;;
;;   (head ... (Stylesheet (@ (src "global.css"))) (Script (@ (src "main.ts"))))
;;
;; links src/styles/global.css and src/scripts/main.ts as content-hashed
;; files in _assets/css/ and _assets/js/.
;; - Stylesheets: plain CSS is only minified. Sass (.scss, .sass), a
;;   postcss.config in the project, or `@import "tailwindcss"` run it
;;   through Node (the process that renders framework islands), with the
;;   project's own npm packages.
;; - Scripts (chezstro-ui2.2): TypeScript, JSX, or JavaScript that imports
;;   anything is bundled with esbuild, npm packages included; JavaScript
;;   without imports is only minified (when esbuild is there).
;; Every file of a kind (but _partials and hidden files) is processed in each
;; build and listed in .chezstro-cache/<kind>.ss, so pages rendered per
;; request link the build's files without processing them again.
(library (chezstro assets)
  (export expand-stylesheet stylesheet-url expand-script script-url
          reset-assets! prepare-assets! asset-manifest-files
          stylesheet-manifest-file stylesheet-sources script-sources
          needs-node? script-needs-node? tailwind-import? tailwind-v4-import?)
  (import (chezscheme) (chezstro util) (chezstro json) (chezstro context)
          (only (chezstro css) minify-css)   ; chezstro-ui2.3
          (only (chezstro island-ssr) node-call)
          (only (chezstro island-modules) jsx-import-source maybe-minify-js)   ; chezstro-ui2.2, chezstro-ui2.3
          (only (chezstro request) current-request))

  ;; chezstro-ui2.2: one kind of processed asset
  (define-record-type kind
    (fields who dir out-dir ext own? process
            (mutable done) (mutable manifest) lock))
  (define (make-kind* who dir out-dir ext own? process)
    (make-kind who dir out-dir ext own? process (make-hashtable string-hash string=?) #f (make-mutex)))

  (define (fail who fmt . args)
    (raise (condition (make-error) (make-who-condition who) (make-message-condition (apply format fmt args)))))

  (define (fnv64 bv)
    (let loop ([i 0] [h #xcbf29ce484222325])
      (if (= i (bytevector-length bv))
          h
          (loop (+ i 1) (logand (* (logxor h (bytevector-u8-ref bv i)) #x100000001b3) #xFFFFFFFFFFFFFFFF)))))
  (define (short-hash s)
    (let ([h (number->string (fnv64 (string->utf8 s)) 36)])
      (string-downcase (substring h 0 (min 8 (string-length h))))))

  (define (absolute p) (if (and (> (string-length p) 0) (char=? (string-ref p 0) #\/)) p (path-join (current-directory) p)))
  (define (ends-with? rel exts) (let ([r (string-downcase rel)]) (exists (lambda (e) (string-suffix? e r)) exts)))
  ;; a partial (_x.scss) or a hidden file, in any folder, is never its own file
  (define (public-name? rel)
    (not (exists (lambda (seg) (or (string-prefix? "_" seg) (string-prefix? "." seg))) (path-split-segments rel))))
  (define (read-text file) (let ([s (read-file-string file)]) (if (string? s) s "")))

  ;; One request to the Node process; -> the answer's text under key
  (define (via-node k rel why fields key)
    (let* ([r (node-call (format "~a ~a" (kind-who k) rel) why fields)]
           [out (assq key r)] [err (assq 'error r)])
      (cond
        [(and out (string? (cdr out))) (cdr out)]
        [err (fail (kind-who k) "~a failed to process:\n  ~a" rel (string-replace-all (format "~a" (cdr err)) "\n" "\n  "))]
        [else (fail (kind-who k) "~a: Node's answer had no ~a" rel key)])))

  ;; ------------------------------------------------------------ stylesheets

  (define postcss-configs '("postcss.config.mjs" "postcss.config.js" "postcss.config.cjs"))
  (define (sass? rel) (ends-with? rel '(".scss" ".sass")))
  (define (stylesheet? rel) (ends-with? rel '(".css" ".scss" ".sass")))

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

  (define styles
    (make-kind* 'Stylesheet "styles" "css" ".css"
                (lambda (rel) (and (stylesheet? rel) (public-name? rel)))
                (lambda (k rel file)
                  (let ([css (read-text file)])
                    (let ([css (if (not (needs-node? (current-root) rel css))
                                   css
                                   (via-node k rel
                                             (cons* 'Stylesheet
                                                    (format "src/styles/~a is processed (Sass, PostCSS or Tailwind) with Node.js, as in Astro" rel)
                                                    ", and install the packages it uses in the project (npm install ...).")
                                             (string-append "\"op\":\"css\",\"file\":" (json->string (absolute file))
                                                            ",\"root\":" (json->string (absolute (current-root))))
                                             'css))])
                      (if (minify-output?) (minify-css css) css))))))   ; chezstro-ui2.3

  ;; ------------------------------------------------------------ scripts
  ;; chezstro-ui2.2

  (define (script-file? rel) (ends-with? rel '(".js" ".mjs" ".ts" ".mts" ".tsx" ".jsx")))
  (define (identifier-char? c) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\_ #\$))))
  ;; js with comments gone and every string and template emptied ("" stays,
  ;; so `import "x"` still reads as an import)
  (define (js-code-only js)
    (let ([n (string-length js)])
      (let-values ([(out get) (open-string-output-port)])
        (let loop ([i 0])
          (cond
            [(>= i n) (get)]
            [(and (char=? (string-ref js i) #\/) (< (+ i 1) n) (char=? (string-ref js (+ i 1)) #\/))
             (let ([e (string-contains js "\n" i)]) (put-char out #\space) (loop (if e e n)))]
            [(and (char=? (string-ref js i) #\/) (< (+ i 1) n) (char=? (string-ref js (+ i 1)) #\*))
             (let ([e (string-contains js "*/" (+ i 2))]) (put-char out #\space) (loop (if e (+ e 2) n)))]
            [(memv (string-ref js i) '(#\" #\' #\`))
             (let ([q (string-ref js i)])
               (put-char out q) (put-char out q)
               (let str ([k (+ i 1)])
                 (cond [(>= k n) (loop n)]
                       [(char=? (string-ref js k) #\\) (str (+ k 2))]
                       [(char=? (string-ref js k) q) (loop (+ k 1))]
                       [else (str (+ k 1))])))]
            [else (put-char out (string-ref js i)) (loop (+ i 1))])))))
  ;; Positions of word in code as a whole word. -> list of indexes past it
  (define (word-ends code word)
    (let ([n (string-length code)] [m (string-length word)])
      (let loop ([from 0] [acc '()])
        (let ([i (string-contains code word from)])
          (if (not i)
              (reverse acc)
              (loop (+ i 1)
                    (if (and (or (= i 0) (not (or (identifier-char? (string-ref code (- i 1))) (char=? (string-ref code (- i 1)) #\.))))
                             (or (= (+ i m) n) (not (identifier-char? (string-ref code (+ i m))))))
                        (cons (+ i m) acc)
                        acc)))))))
  (define (skip-ws code i) (if (and (< i (string-length code)) (char-whitespace? (string-ref code i))) (skip-ws code (+ i 1)) i))
  ;; TypeScript and JSX always need esbuild; JavaScript only to bundle its
  ;; imports: import x from, import {..}, import "x", import(...), and
  ;; export * from, export {..} from
  (define (script-needs-node? rel js)
    (and (or (not (ends-with? rel '(".js" ".mjs")))
             (let* ([code (js-code-only js)] [n (string-length code)])
               (or (exists (lambda (e)
                             (let ([j (skip-ws code e)])
                               (and (< j n) (let ([c (string-ref code j)])
                                              (or (memv c '(#\{ #\* #\" #\' #\( #\`)) (identifier-char? c))))))
                           (word-ends code "import"))
                   (exists (lambda (e)
                             (let ([j (skip-ws code e)])
                               (and (< j n)
                                    (case (string-ref code j)
                                      [(#\*) #t]
                                      [(#\{) (let ([close (string-contains code "}" j)])
                                               (and close (let ([k (skip-ws code (+ close 1))])
                                                            (and (<= (+ k 4) n) (string=? (substring code k (+ k 4)) "from")))))]
                                      [else #f]))))
                           (word-ends code "export")))))
         #t))

  (define scripts
    (make-kind* 'Script "scripts" "js" ".js"
                (lambda (rel) (and (script-file? rel) (public-name? rel) (not (ends-with? rel '(".d.ts" ".d.mts")))))
                (lambda (k rel file)
                  (let ([js (read-text file)])
                    (if (not (script-needs-node? rel js))
                        (maybe-minify-js (string-append "src/scripts/" rel) js)   ; chezstro-ui2.3
                        (via-node k rel
                                  (cons* 'Script
                                         (format "src/scripts/~a is bundled with esbuild in Node.js, as Astro bundles scripts" rel)
                                         ", and install esbuild and the packages it imports in the project (npm install esbuild ...).")
                                  (string-append "\"op\":\"js\",\"file\":" (json->string (absolute file))
                                                 ",\"root\":" (json->string (absolute (current-root)))
                                                 ",\"bundlePackages\":true"
                                                 ",\"jsxImportSource\":" (json->string (jsx-import-source))
                                                 ",\"minify\":" (if (minify-output?) "true" "false"))   ; chezstro-ui2.3
                                  'js))))))

  ;; ------------------------------------------------------------ shared

  (define kinds (list styles scripts))
  (define (kind-src-dir k) (path-join (current-root) "src" (kind-dir k)))
  (define (manifest-file k) (path-join (current-root) ".chezstro-cache" (string-append (kind-dir k) ".ss")))
  (define (stylesheet-manifest-file) (manifest-file styles))
  (define (asset-manifest-files) (map manifest-file kinds))

  (define (reset-assets!)
    (for-each (lambda (k) (with-mutex (kind-lock k) (hashtable-clear! (kind-done k)) (kind-manifest-set! k #f))) kinds))

  ;; Process rel now, write it to the output and remember its URL.
  (define (emit! k rel)
    (let ([file (path-join (kind-src-dir k) rel)])
      (unless (file-regular? file)
        (fail (kind-who k) "no src/~a/~a~a" (kind-dir k) rel
              (if (file-regular? (path-join (current-root) "public" rel))
                  (format " (public/~a is served as written: ~a)" rel
                          (if (eq? k styles)
                              (format "link it with (link (@ (rel \"stylesheet\") (href \"/~a\")))" rel)
                              (format "load it with (script (@ (type \"module\") (src \"/~a\")))" rel)))
                  "")))
      (let* ([text ((kind-process k) k rel file)]
             [base (let ([segs (path-split-segments rel)]) (list-ref segs (- (length segs) 1)))]
             ;; a name safe in a URL (a # would start a fragment)
             [stem (let ([s (list->string (map (lambda (c) (if (and (< (char->integer c) 128)
                                                                     (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\_ #\-))))
                                                                c #\-))
                                                 (string->list (path-root base))))])
                     (if (string=? s "") (if (eq? k styles) "style" "script") s))]
             [name (string-append (kind-out-dir k) "/" stem "." (short-hash text) (kind-ext k))]
             [out (current-out-dir)])
        (when out
          (let ([dest (path-join out "_assets" name)])
            ;; a hashed name never changes content
            (unless (file-exists? dest) (write-file-string dest text))))
        (let ([url (path-join (config-ref 'base "/") "_assets" name)])
          (hashtable-set! (kind-done k) rel url)
          url))))

  ;; the last build's list, read by a process that didn't build, and read
  ;; again when a build replaces it: (mtime . alist)
  (define (from-manifest k rel)
    (let* ([f (manifest-file k)]
           [m (and (file-regular? f) (file-mtime f))])
      (unless (and (kind-manifest k) (equal? (car (kind-manifest k)) m))
        (kind-manifest-set! k (cons m (or (and m (guard (c [#t #f])
                                                   (let ([x (call-with-input-file f read)]) (and (list? x) x))))
                                         '()))))
      (let ([p (assoc rel (cdr (kind-manifest k)))]) (and p (string? (cdr p)) (cdr p)))))

  ;; "./a//b.css" is "a/b.css", the name the manifest knows it by
  (define (clean-rel k src)
    (let* ([segs (filter (lambda (s) (not (string=? s ".")))
                         (path-split-segments (if (symbol? src) (symbol->string src) src)))]
           [rel (string-join segs "/")])
      (when (or (null? segs) (member ".." segs))
        (fail (kind-who k) "src must name a file in src/~a/, as (src ~s)" (kind-dir k) (if (eq? k styles) "global.css" "main.ts")))
      (unless ((kind-own? k) rel)
        (if (and (if (eq? k styles) (stylesheet? rel) (script-file? rel))
                 (not (ends-with? rel '(".d.ts" ".d.mts"))))
            (fail (kind-who k) "~a is a partial or a hidden file: use it from another ~a" rel
                  (if (eq? k styles) "sheet (@use, @import)" "script (import)"))
            (fail (kind-who k) "~a: ~a" rel
                  (if (eq? k styles) "a stylesheet is a .css, .scss or .sass file"
                      "a script is a .js, .mjs, .ts, .mts, .tsx or .jsx file (not a .d.ts)"))))
      rel))

  ;; -> URL of the processed file
  (define (asset-url k src)
    (let ([rel (clean-rel k src)])
      (with-mutex (kind-lock k)
        (or (hashtable-ref (kind-done k) rel #f)
            ;; a page rendered per request, by a server that didn't build
            ;; chezstro-zeh: not dev, which built and whose manifest isn't written
            (and (current-request) (not (current-dev?)) (from-manifest k rel))
            (emit! k rel)))))

  (define (src-of k props)
    (let ([src (let ([p (assq 'src props)]) (and p (cdr p)))])
      (unless (or (string? src) (symbol? src))
        (fail (kind-who k) "~a needs (src ~s), a file in src/~a/" (kind-who k)
              (if (eq? k styles) "global.css" "main.ts") (kind-dir k)))
      src))
  (define (other-attrs props drop)
    (map (lambda (p) (list (car p) (cdr p))) (filter (lambda (p) (not (memq (car p) drop))) props)))

  (define (stylesheet-url src) (asset-url styles src))
  (define (script-url src) (asset-url scripts src))   ; chezstro-ui2.2

  ;; (Stylesheet (@ (src "global.css") (media "print")))
  (define (expand-stylesheet props)
    `(link (@ (rel "stylesheet") (href ,(stylesheet-url (src-of styles props)))
              ,@(other-attrs props '(src rel href)))))

  ;; chezstro-ui2.2: (Script (@ (src "main.ts"))): a module script, which
  ;; is deferred and runs once however often a page names it
  (define (expand-script props)
    `(script (@ (type "module") (src ,(script-url (src-of scripts props)))
                ,@(other-attrs props '(src type)))))

  (define (sources k) (filter (kind-own? k) (directory-walk (kind-src-dir k))))
  (define (stylesheet-sources) (sources styles))
  (define (script-sources) (sources scripts))

  ;; End of a build: every file, used by a prerendered page or not, so the
  ;; server has them all; then the list for it.
  ;; write-manifest? is #f for a build the server won't serve (chezstro check)
  (define (prepare-assets! write-manifest?)
    (for-each
      (lambda (k)
        (let ([rels (sources k)])
          (with-mutex (kind-lock k)
            (for-each (lambda (rel) (unless (hashtable-ref (kind-done k) rel #f) (emit! k rel))) rels)
            (let ([f (manifest-file k)])
              (cond
                [(not write-manifest?) (void)]
                [(null? rels) (when (file-exists? f) (delete-file f))]
                [else (write-file-string f (format "~s" (map (lambda (rel) (cons rel (hashtable-ref (kind-done k) rel #f))) rels)))])))))
      kinds))
  )
