#!chezscheme
;; chezstro-ui2.2
;; Islands written in TypeScript or JSX: src/islands/Counter.tsx (or .ts,
;; .jsx) is compiled with esbuild, in the Node process that renders
;; framework islands, to the module the browser loads as
;; _islands/Counter.js and the server renders from. Its own imports
;; (./util.ts) are bundled in; npm packages stay imports, resolved by the
;; import map in the browser and by node_modules on the server, so one copy
;; of a framework serves every island. A plain Counter.js is used as written.
(library (chezstro island-modules)
  (export island-source island-module reset-island-modules! emit-island-modules!
          compiled-island-ext? jsx-import-source
          maybe-minify-js)   ; chezstro-ui2.3
  (import (chezscheme) (chezstro util) (chezstro json) (chezstro context)
          (only (chezstro island-ssr) node-call)
          (only (chezstro request) current-request))

  (define compiled-exts '(".ts" ".tsx" ".jsx"))
  (define (compiled-island-ext? rel)
    (let ([r (string-downcase rel)]) (exists (lambda (e) (string-suffix? e r)) compiled-exts)))

  (define lock (make-mutex))
  ;; island name -> compiled file, for this build
  (define done (make-hashtable string-hash string=?))
  (define (reset-island-modules!) (with-mutex lock (hashtable-clear! done)))

  (define (fail fmt . args)
    (raise (condition (make-error) (make-who-condition 'island) (make-message-condition (apply format fmt args)))))

  (define (islands-dir) (src-path "islands"))
  (define (cache-dir) (path-join (current-root) ".chezstro-cache" "islands"))
  (define (absolute p) (if (and (> (string-length p) 0) (char=? (string-ref p 0) #\/)) p (path-join (current-directory) p)))

  ;; src/islands/<name>.{js,ts,tsx,jsx}, or #f
  (define (island-source name)
    (let ([found (filter file-regular?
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

  (define (compile-island name src)
    (let* ([r (node-call (string-append "island " name)
                         (cons* 'island
                                (format "island ~a is ~a, compiled with esbuild in Node.js" name
                                        (substring src (+ 1 (string-length (islands-dir))) (string-length src)))
                                " (npm install esbuild), or write it in plain JavaScript.")
                         (string-append "\"op\":\"js\",\"file\":" (json->string (absolute src))
                                        ",\"root\":" (json->string (absolute (current-root)))
                                        ",\"bundlePackages\":false"
                                        ",\"jsxImportSource\":" (json->string (jsx-import-source))
                                        ",\"minify\":" (if (minify-output?) "true" "false")))]   ; chezstro-ui2.3
           [out (assq 'js r)] [err (assq 'error r)])
      (cond
        [(and out (string? (cdr out))) (cdr out)]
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

  ;; chezstro-ui2.3
  ;; Plain JavaScript, minified in a build when the project has esbuild
  ;; (a project without it builds without Node, its JavaScript as written).
  (define (maybe-minify-js who code)
    (if (and (minify-output?) (file-directory? (path-join (current-root) "node_modules" "esbuild"))
             (not (string=? code "")))
        (let* ([r (node-call who
                             (cons* 'island (format "~a is minified with esbuild in Node.js" who)
                                    ", or build with (minify . #f).")
                             (string-append "\"op\":\"minify-js\",\"code\":" (json->string code)))]
               [out (assq 'js r)] [err (assq 'error r)])
          (cond
            [(and out (string? (cdr out))) (cdr out)]
            [err (fail "~a failed to minify:\n  ~a" who (string-replace-all (format "~a" (cdr err)) "\n" "\n  "))]
            [else code]))
        code))

  ;; End of a build: every compiled island into out-dir/_islands/.
  (define (emit-island-modules! out-dir)
    (for-each
      (lambda (rel)
        ;; a declaration file (types.d.ts) is types only
        (when (and (compiled-island-ext? rel) (not (string-contains rel "/"))
                   (not (string-suffix? ".d.ts" (string-downcase rel))))
          (let* ([name (path-root rel)] [f (island-module name)])
            (copy-file f (path-join out-dir "_islands" (string-append name ".js"))))))
      (directory-walk (islands-dir))))
  )
