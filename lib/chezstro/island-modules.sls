#!chezscheme
;; chezstro-ui2.2
;; Islands written in TypeScript or JSX: src/islands/Counter.tsx (or .ts,
;; .jsx) is compiled with esbuild, in the Node process that renders
;; framework islands, to the module the browser loads as
;; _islands/Counter.js and the server renders from. Its own imports
;; (./util.ts) are bundled in; npm packages stay imports, resolved by the
;; import map in the browser and by node_modules on the server, so one copy
;; of a framework serves every island. A plain Counter.js is only minified.
(library (chezstro island-modules)
  (export island-source island-module reset-island-modules! emit-island-modules!
          island-ssr-module   ; chezstro-ui2.5
          compiled-island-ext? jsx-import-source
          maybe-minify-js)   ; chezstro-ui2.3
  (import (chezscheme) (chezstro util) (chezstro json) (chezstro context)
          (only (chezstro island-ssr) node-call)
          (only (chezstro request) current-request))

  (define compiled-exts '(".ts" ".tsx" ".jsx" ".svelte"))   ; chezstro-ui2.5: and .svelte
  (define (compiled-island-ext? rel)
    (let ([r (string-downcase rel)]) (exists (lambda (e) (string-suffix? e r)) compiled-exts)))

  (define lock (make-mutex))
  ;; island name -> compiled file, for this build
  (define done (make-hashtable string-hash string=?))
  ;; a new build compiles afresh, so a deleted island's file goes too
  (define (reset-island-modules!)
    (with-mutex lock
      (hashtable-clear! done)
      (hashtable-clear! ssr-done)   ; chezstro-ui2.5
      (for-each
        (lambda (c)
          (when (file-directory? c)
            (for-each (lambda (f) (guard (e [#t (void)]) (delete-file (path-join c f)))) (directory-list c))))
        (list (cache-dir) (ssr-cache-dir)))))

  (define (fail fmt . args)
    (raise (condition (make-error) (make-who-condition 'island) (make-message-condition (apply format fmt args)))))

  (define (islands-dir) (src-path "islands"))
  (define (cache-dir) (path-join (current-root) ".chezstro-cache" "islands"))
  (define (ssr-cache-dir) (path-join (current-root) ".chezstro-cache" "islands-ssr"))   ; chezstro-ui2.5
  (define ssr-done (make-hashtable string-hash string=?))
  (define (absolute p) (if (and (> (string-length p) 0) (char=? (string-ref p 0) #\/)) p (path-join (current-directory) p)))

  ;; src/islands/<name>.{js,ts,tsx,jsx}, or #f
  (define (island-source name)
    (let ([found (filter (lambda (f) (and (file-regular? f)
                                          ;; a compiled island sits in src/islands/ itself, as it's served
                                          (or (not (compiled-island-ext? f)) (not (string-contains name "/")))))
                         (map (lambda (e) (path-join (islands-dir) (string-append name e)))
                              (cons ".js" compiled-exts)))])
      (when (> (length found) 1)
        (fail "island ~a has more than one source: ~a; keep one" name
              (string-join (map (lambda (f) (substring f (+ 1 (string-length (islands-dir))) (string-length f))) found) ", ")))
      (and (pair? found) (car found))))

  ;; React's automatic JSX runtime, or Preact's when the import map has
  ;; Preact and not React; (jsx-import-source . "preact") decides it.
  (define (jsx-import-source)
    (let ([c (config-ref 'jsx-import-source #f)]
          [m (let ([m (config-ref 'import-map '())]) (if (list? m) m '()))])
      (cond
        [(string? c) c]
        [(and (assoc "preact" m) (not (assoc "react" m))) "preact"]
        [else "react"])))

  (define compile-island
    (case-lambda
      [(name src) (compile-island* name src #f)]
      [(name src ssr?) (compile-island* name src ssr?)]))   ; chezstro-ui2.5: the server's build
  (define (compile-island* name src ssr?)
    (let* ([r (node-call (string-append "island " name)
                         (cons* 'island
                                (format "island ~a is ~a, compiled with esbuild in Node.js" name
                                        (substring src (+ 1 (string-length (islands-dir))) (string-length src)))
                                " (npm install esbuild), or write it in plain JavaScript.")
                         (string-append "\"op\":\"js\",\"file\":" (json->string (absolute src))
                                        ",\"root\":" (json->string (absolute (current-root)))
                                        ",\"bundlePackages\":false"
                                        ",\"frameworks\":true,\"ssr\":" (if ssr? "true" "false")   ; chezstro-ui2.5
                                        ",\"jsxImportSource\":" (json->string (jsx-import-source))
                                        ",\"minify\":" (if (minify-output?) "true" "false")))]   ; chezstro-ui2.3
           [out (assq 'js r)] [err (assq 'error r)])
      (cond
        [(and out (string? (cdr out)))
         (if ssr? (cons (cdr out) (let ([c (assq 'css r)]) (if (and c (string? (cdr c))) (cdr c) ""))) (cdr out))]
        [err (fail "island ~a failed to compile:\n  ~a" name (string-replace-all (format "~a" (cdr err)) "\n" "\n  "))]
        [else (fail "island ~a: Node's answer had no JavaScript" name)])))

  ;; The module for island name: its source when that is plain JavaScript,
  ;; else the compiled file. -> path, or #f with no source
  (define (island-module name)
    (let ([src (island-source name)])
      (cond
        [(not src) #f]
        [(not (compiled-island-ext? src)) src]
        [else
         (let ([out (path-join (cache-dir) (string-append name ".js"))])
           (with-mutex lock
             (or (hashtable-ref done name #f)
                 ;; a page rendered per request uses the build's file
                 (and (current-request) (file-regular? out) out)
                 (begin
                   (write-file-string out (compile-island name src))
                   (hashtable-set! done name out)
                   out))))])))

;; chezstro-ui2.5
  ;; Svelte and Solid compile differently for the server: a .svelte island,
  ;; or a .jsx/.tsx one that imports solid-js, gets a server build too.
  ;; -> (file . css), or #f for any other island
  (define (island-ssr-module name)
    (let ([src (island-source name)])
      (and src
           (let ([s (string-downcase src)])
             (or (string-suffix? ".svelte" s)
                 (and (or (string-suffix? ".jsx" s) (string-suffix? ".tsx" s))
                      (let ([text (read-file-string src)])
                        (and (string? text)
                             (or (string-contains text "from 'solid-js") (string-contains text "from \"solid-js")))))))
           (let ([out (path-join (ssr-cache-dir) (string-append name ".js"))]
                 [css (path-join (ssr-cache-dir) (string-append name ".css"))])
             (with-mutex lock
               (or (hashtable-ref ssr-done name #f)
                   (and (current-request) (file-regular? out)
                        (cons out (let ([c (read-file-string css)]) (if (string? c) c ""))))
                   (let ([r (compile-island name src #t)])
                     (write-file-string out (car r))
                     (write-file-string css (cdr r))
                     (hashtable-set! ssr-done name (cons out (cdr r)))
                     (cons out (cdr r)))))))))

  ;; chezstro-ui2.3
  ;; Plain JavaScript, minified in a build when the project has esbuild
  ;; (a project without it builds without Node, its JavaScript as written).
  (define (maybe-minify-js who code)
    (if (and (minify-output?) (file-directory? (path-join (current-root) "node_modules" "esbuild"))
             (not (string=? code "")))
        (let* ([r (node-call who
                             (cons* (if (string-prefix? "src/scripts/" who) 'Script 'island)
                                    (format "~a is minified with esbuild in Node.js" who)
                                    ", or build with (minify . #f).")
                             (string-append "\"op\":\"minify-js\",\"file\":" (json->string who)
                                            ",\"code\":" (json->string code)))]
               [out (assq 'js r)] [err (assq 'error r)])
          (cond
            [(and out (string? (cdr out))) (cdr out)]
            [err (raise (condition (make-error) (make-who-condition (if (string-prefix? "src/scripts/" who) 'Script 'island))
                                   (make-message-condition
                                     (format "~a failed to minify:\n  ~a" who (string-replace-all (format "~a" (cdr err)) "\n" "\n  ")))))]
            [else code]))
        code))

  ;; The browser finds the JSX runtime through the import map: an island
  ;; that imports react/jsx-runtime needs it there, next to react.
  (define (check-jsx-runtime name js)
    (let ([m (let ([m (config-ref 'import-map '())]) (if (list? m) m '()))])
      (for-each
        (lambda (pkg)
          (let ([spec (string-append pkg "/jsx-runtime")])
            (when (and (string? js)
                       (or (string-contains js (string-append "\"" spec "\"")) (string-contains js (string-append "'" spec "'")))
                       (assoc pkg m) (not (assoc spec m)))
              (fail "island ~a imports ~a, which the import map doesn't have: add (~s . ~s) to import-map (chezstro add ~a adds it)"
                    name spec spec
                    (let ([base (cdr (assoc pkg m))]) (if (string? base) (string-append base "/jsx-runtime") "url"))
                    pkg))))
        '("react" "preact"))))

;; chezstro-ui2.5
  ;; Every package a compiled island imports needs the import map: its name,
  ;; or a "pkg/" prefix entry for subpaths (svelte/internal/client).
  (define (check-imports name js)
    (when (string? js)
      (let* ([m (let ([m (config-ref 'import-map '())]) (if (list? m) m '()))]
             [keys (map (lambda (p) (let ([k (car p)]) (if (symbol? k) (symbol->string k) k))) (filter pair? m))]
             [mapped? (lambda (s) (exists (lambda (k) (or (string=? k s) (and (string-suffix? "/" k) (string-prefix? k s)))) keys))]
             [missing (filter (lambda (s) (not (mapped? s))) (bare-imports js))])
        (when (pair? missing)
          (let* ([pkg (lambda (s) (let ([parts (string-split s #\/)])
                                    (if (and (string-prefix? "@" s) (pair? (cdr parts))) (string-append (car parts) "/" (cadr parts)) (car parts))))]
                 [s (car missing)])
            (fail "island ~a imports ~a, which the import map doesn't have: add (~s . \"https://esm.sh/~a\")~a to import-map"
                  name (string-join missing ", ") s s
                  (if (string=? s (pkg s)) "" (format ", or (~s . \"https://esm.sh/~a/\") for every ~a/ import" (string-append (pkg s) "/") (pkg s) (pkg s)))))))))
  ;; import "x" / from "x" / import("x") with a bare x, in esbuild's output
  (define (bare-imports js)
    (let ([n (string-length js)])
      (let loop ([i 0] [acc '()])
        (let ([q (let find ([k i]) (cond [(>= k n) #f] [(memv (string-ref js k) '(#\" #\')) k] [else (find (+ k 1))]))])
          (if (not q)
              (reverse acc)
              (let* ([e (string-index-from js (string-ref js q) (+ q 1))]
                     [s (and e (substring js (+ q 1) e))]
                     [before (let back ([k (- q 1)]) (if (and (>= k 0) (memv (string-ref js k) '(#\space #\( #\newline))) (back (- k 1)) k))]
                     [word (lambda (w) (and (>= (- before (string-length w)) -1)
                                            (string=? (substring js (max 0 (+ (- before (string-length w)) 1)) (+ before 1)) w)))])
                (loop (if e (+ e 1) n)
                      (if (and s (> (string-length s) 0)
                               (not (memv (string-ref s 0) '(#\. #\/)))
                               (not (string-contains s ":"))
                               (not (string-contains s " "))
                               (or (word "from") (word "import"))
                               (not (member s acc)))
                          (cons s acc)
                          acc))))))))

  ;; End of a build: every compiled island into out-dir/_islands/.
  (define (emit-island-modules! out-dir)
    (for-each
      (lambda (rel)
        ;; a declaration file (types.d.ts) is types only
        (when (and (compiled-island-ext? rel) (not (string-contains rel "/"))
                   (not (string-suffix? ".d.ts" (string-downcase rel))))
          (let* ([name (path-root rel)] [f (island-module name)])
            (check-jsx-runtime name (read-file-string f))
            (check-imports name (read-file-string f))   ; chezstro-ui2.5
            (copy-file f (path-join out-dir "_islands" (string-append name ".js"))))))
      (directory-walk (islands-dir))))
  )
