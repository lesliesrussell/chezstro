#!chezscheme
;; chezstro-88b.1
;; Scheme islands: (island (@ (component "Counter") (framework "scheme")))
;; with src/islands/Counter.ss. The server renders them here, in Chez;
;; the browser hydrates them with chez-wasm, Chez Scheme's pb kernel in
;; WebAssembly (one Petite session per page, shared by its islands).
;;
;; chez-wasm is found as its preview archive lays it out:
;;   <prefix>/bin/chez-wasm
;;   <prefix>/share/chez-wasm/{kernel.wasm,petite.boot,scheme.boot,runtime.js,ffi.ss}
;; at CHEZSTRO_CHEZ_WASM=<prefix>, or from chez-wasm on the PATH.
(library (chezstro scheme-islands)
  (export chez-wasm-home chez-wasm-describe require-chez-wasm
          emit-scheme-runtime! reset-scheme-islands!
          file-fingerprint
          ;; chezstro-88b.2
          scheme-island-source scheme-island-parts compile-scheme-island compile-scheme-support
          shared-forms browser-forms
          render-scheme-island scheme-props->string   ; chezstro-88b.3
          scheme-island-names emit-scheme-islands! scheme-adapter-js wasm-script-sources)   ; chezstro-88b.4
  (import (chezscheme) (chezstro util) (chezstro context)
          (only (chezstro csp) sha256))

  (define (fail fmt . args)
    (raise (condition (make-error) (make-who-condition 'island) (make-message-condition (apply format fmt args)))))
  (define (shell-quote s) (string-append "'" (string-replace-all s "'" "'\\''") "'"))
  (define (absolute p) (if (and (> (string-length p) 0) (char=? (string-ref p 0) #\/)) p (path-join (current-directory) p)))

  ;; the files a site's pages need, and the two a build compiles with
  (define share-files '("kernel.wasm" "petite.boot" "scheme.boot" "runtime.js" "ffi.ss"))

  ;; directory of an executable named name on the PATH, or #f
  (define (on-path name)
    (let ([path (getenv "PATH")])
      (and path
           (let loop ([dirs (string-split path #\:)])
             (cond [(null? dirs) #f]
                   [(and (not (string=? (car dirs) "")) (file-regular? (path-join (car dirs) name)))
                    (car dirs)]
                   [else (loop (cdr dirs))])))))

  ;; -> (prefix . why-not): prefix when everything is there, else #f and
  ;; what is missing
  (define (locate)
    (let* ([env (let ([e (getenv "CHEZSTRO_CHEZ_WASM")]) (and e (not (string=? e "")) e))]
           [prefix (cond [env (absolute env)]
                         [(on-path "chez-wasm") => (lambda (bin) (path-join (absolute bin) ".."))]
                         [else #f])])
      (if (not prefix)
          (cons #f "chez-wasm isn't on the PATH and CHEZSTRO_CHEZ_WASM isn't set")
          (let ([missing (filter (lambda (f) (not (file-regular? (path-join prefix f))))
                                 (cons "bin/chez-wasm" (map (lambda (f) (path-join "share/chez-wasm" f)) share-files)))])
            (if (null? missing)
                (cons prefix #f)
                (cons #f (format "~a has no ~a" prefix (string-join missing ", "))))))))

  ;; the chez-wasm prefix, or #f
  (define (chez-wasm-home) (car (locate)))

  ;; for chezstro info
  (define (chez-wasm-describe)
    (let ([l (locate)]) (or (car l) (string-append "none (" (cdr l) ")"))))

  ;; the prefix, or an error saying how to get one
  (define (require-chez-wasm who)
    (let ([l (locate)])
      (or (car l)
          (fail "~a is a Scheme island, which the browser runs with chez-wasm: ~a. Put chez-wasm's bin/ on the PATH, or set CHEZSTRO_CHEZ_WASM to the folder with bin/chez-wasm and share/chez-wasm/"
                who (cdr l)))))

  (define (share home f) (path-join home "share" "chez-wasm" f))

  ;; A short content hash for a file name. Hashing megabytes takes a
  ;; moment, so it's kept for as long as the file's size and time stay.
  (define fingerprints (make-hashtable string-hash string=?))
  (define fingerprint-lock (make-mutex))
  (define (hex bv n)
    (apply string-append
           (map (lambda (i) (let ([s (number->string (bytevector-u8-ref bv i) 16)])
                              (if (= (string-length s) 1) (string-append "0" s) s)))
                (iota n))))
  (define (file-fingerprint file)
    (let* ([key (format "~a ~a ~a" file (file-length* file) (file-mtime file))])
      (with-mutex fingerprint-lock
        (or (hashtable-ref fingerprints key #f)
            (let ([h (string-downcase (hex (sha256 (read-file-bytes file)) 5))])
              (hashtable-set! fingerprints key h)
              h)))))
  (define (file-length* f) (call-with-port (open-file-input-port f) port-length))

  ;; name.ext -> name.<hash>.ext
  (define (hashed-name f hash)
    (let ([dot (let loop ([i (- (string-length f) 1)]) (cond [(< i 0) #f] [(char=? (string-ref f i) #\.) i] [else (loop (- i 1))]))])
      (string-append (substring f 0 dot) "." hash (substring f dot (string-length f)))))

  (define (reset-scheme-islands!)   ; chezstro-88b.2: a build compiles afresh
    (with-mutex compile-lock (hashtable-clear! compiled)))

  ;; The browser's runtime into out-dir/_chezstro/scheme/, under names that
  ;; change with their content (so they can be cached for good).
  ;; -> alist: "kernel.wasm" -> "kernel.<hash>.wasm", ...
  (define (emit-scheme-runtime! out-dir home)
    (let ([dir (path-join out-dir "_chezstro" "scheme")])
      (mkdir-p dir)
      (map (lambda (f)
             (let* ([src (share home f)] [name (hashed-name f (file-fingerprint src))])
               (copy-file src (path-join dir name))
               (cons f name)))
           '("kernel.wasm" "petite.boot" "runtime.js"))))

;; chezstro-88b.2
  ;; ------------------------------------------------------------ islands' code
  ;; What an island has on both sides: (prop props 'key [default]).
  (define shared-forms
    '((define prop
        (case-lambda
          [(props key) (prop props key #f)]
          [(props key default) (let ([p (assq key props)]) (if p (cdr p) default))]))))

  ;; What the browser has besides chez-wasm's ffi.ss (js-get, js-call, ...):
  ;; the island registry chezstro's adapter calls, and DOM helpers.
  (define browser-forms
    (append
      shared-forms
      '((define chezstro-islands (make-hashtable string-hash string=?))   ; name -> (render . mount)
        (define chezstro-mounted (make-hashtable string-hash string=?))   ; uid -> (root done subscriptions)
        (define chezstro-subscriptions #f)   ; while an island mounts: its dom-on listeners
        (define chezstro-document (js-get (js-global) "document"))
        (define (chezstro-island-define! name render mount)
          (hashtable-set! chezstro-islands name (cons render mount)))

        ;; a JavaScript string for s, for the length of (f handle)
        (define (chezstro-with-string s f)
          (let ([h (js-string s)])
            (let ([r (f h)]) (js-release! h) r)))
        (define (chezstro-truthy? h) (let ([t (js-text h)]) (js-release! h) (string=? t "true")))

        ;; ---- DOM helpers
        (define (dom-query node selector)   ; -> handle, or #f
          (let ([h (chezstro-with-string selector (lambda (s) (js-call node "querySelector" s)))])
            (if (member (js-text h) '("null" "undefined")) (begin (js-release! h) #f) h)))
        (define (dom-query-all node selector)   ; -> list of handles
          (let* ([nl (chezstro-with-string selector (lambda (s) (js-call node "querySelectorAll" s)))]
                 [n (let ([l (js-get nl "length")]) (let ([v (string->number (js-text l))]) (js-release! l) v))])
            (let loop ([i (- n 1)] [acc '()])
              (if (< i 0)
                  (begin (js-release! nl) acc)
                  (loop (- i 1) (cons (let ([k (js-json (number->string i))]) (let ([e (js-call nl "item" k)]) (js-release! k) e)) acc))))))
        (define (dom-get node name)   ; a property, as a string
          (let ([h (js-get node name)]) (let ([t (js-text h)]) (js-release! h) t)))
        (define (dom-set! node name value)   ; a property, from a string
          (chezstro-with-string value (lambda (v) (js-set! node name v))))
        (define (dom-text node) (dom-get node "textContent"))
        (define (dom-text! node s) (dom-set! node "textContent" s))
        (define (dom-value node) (dom-get node "value"))
        (define (dom-value! node s) (dom-set! node "value" s))
        (define (dom-attr node name)   ; -> string, or #f when it's not there
          (chezstro-with-string name
            (lambda (n)
              (and (chezstro-truthy? (js-call node "hasAttribute" n))
                   (let ([h (js-call node "getAttribute" n)]) (let ([t (js-text h)]) (js-release! h) t))))))
        (define (dom-attr! node name value)   ; value #f removes it
          (chezstro-with-string name
            (lambda (n)
              (if value
                  (chezstro-with-string value (lambda (v) (js-release! (js-call node "setAttribute" n v))))
                  (js-release! (js-call node "removeAttribute" n))))))
        ;; a listener; those added while an island mounts go when it unmounts
        (define (dom-on node event proc)
          (let ([sub (js-listen node event proc)])
            (when chezstro-subscriptions (set! chezstro-subscriptions (cons sub chezstro-subscriptions)))
            sub))
        (define (dom-off sub) (js-unlisten! sub))
        (define (dom-render! node sxml) (dom-set! node "innerHTML" (sxml->html sxml)))

        ;; ---- SXML -> HTML, as chezstro writes it on the server
        (define (chezstro-escape s attr?)
          (let-values ([(out get) (open-string-output-port)])
            (string-for-each
              (lambda (c)
                (case c
                  [(#\&) (put-string out "&amp;")]
                  [(#\<) (put-string out "&lt;")]
                  [(#\>) (put-string out "&gt;")]
                  [(#\") (if attr? (put-string out "&quot;") (put-char out c))]
                  [else (put-char out c)]))
              s)
            (get)))
        (define (chezstro-value->string v)
          (cond [(string? v) v]
                [(number? v) (number->string v)]
                [(symbol? v) (symbol->string v)]
                [(char? v) (string v)]
                ;; chezstro-88b.5: joined as the server joins them, "" included
                [(list? v) (let ([xs (map chezstro-value->string (filter (lambda (x) x) v))])
                             (if (null? xs) ""
                                 (fold-left (lambda (acc s) (string-append acc " " s)) (car xs) (cdr xs))))]
                [else (format "~a" v)]))
        (define (sxml->html node)
          (let-values ([(out get) (open-string-output-port)])
            (let render ([node node] [raw-text? #f])
              (cond
                [(or (not node) (null? node) (eq? node (void))) (void)]
                [(string? node) (put-string out (if raw-text? node (chezstro-escape node #f)))]
                [(number? node) (put-string out (number->string node))]
                [(char? node) (put-string out (chezstro-escape (string node) #f))]
                [(symbol? node) (put-string out (chezstro-escape (symbol->string node) #f))]
                [(and (pair? node) (symbol? (car node)))
                 (case (car node)
                   [(*raw*) (for-each (lambda (s) (put-string out (chezstro-value->string s))) (cdr node))]
                   [(*comment*) (put-string out "<!--")
                                (for-each (lambda (s) (put-string out (chezstro-value->string s))) (cdr node))
                                (put-string out "-->")]
                   [(*doctype*) (put-string out "<!DOCTYPE ")
                                (put-string out (if (pair? (cdr node)) (chezstro-value->string (cadr node)) "html"))
                                (put-string out ">")]
                   [(@) (void)]
                   [else
                    (let* ([tag (symbol->string (car node))]
                           [attrs? (and (pair? (cdr node)) (pair? (cadr node)) (eq? (car (cadr node)) '@))]
                           [children (if attrs? (cddr node) (cdr node))])
                      (put-char out #\<) (put-string out tag)
                      (when attrs?
                        (for-each
                          (lambda (a)
                            (let ([val (if (null? (cdr a)) #t (cadr a))])
                              (cond [(eq? val #f) (void)]
                                    [(eq? val #t) (put-char out #\space) (put-string out (symbol->string (car a)))]
                                    [else (put-char out #\space) (put-string out (symbol->string (car a)))
                                          (put-string out "=\"") (put-string out (chezstro-escape (chezstro-value->string val) #t))
                                          (put-char out #\")])))
                          (cdr (cadr node))))
                      (put-char out #\>)
                      (unless (memq (car node) '(area base br col embed hr img input link meta param source track wbr))
                        (let ([raw? (and (memq (car node) '(script style)) #t)])
                          (for-each (lambda (c) (render c raw?)) children))
                        (put-string out "</") (put-string out tag) (put-char out #\>)))])]
                [(pair? node) (for-each (lambda (c) (render c raw-text?)) node)]
                [else (put-string out (chezstro-escape (chezstro-value->string node) #f))]))
            (get)))

        ;; ---- what chezstro's adapter calls
        ;; the element with data-chz-scheme=uid: render it when the server
        ;; didn't (no ssr attribute), then mount
        (define (chezstro-hydrate! uid)
          (let ([root (dom-query chezstro-document (string-append "[data-chz-scheme=\"" uid "\"]"))])
            (unless root (error 'chezstro "no element for island" uid))
            (let* ([name (dom-attr root "component")]
                   [entry (hashtable-ref chezstro-islands name #f)]
                   [text (dom-attr root "scheme-props")]
                   [props (if text (read (open-input-string text)) '())])
              (unless entry (js-release! root) (error 'chezstro (format "island ~a isn't loaded" name)))
              ;; chezstro-88b.5: an island that fails keeps nothing: its
              ;; listeners go, and so does its root
              (set! chezstro-subscriptions '())
              ;; a warning isn't caught: it goes on as it would without the guard
              (guard (c [(not (warning? c)) (for-each js-unlisten! chezstro-subscriptions)
                            (set! chezstro-subscriptions #f)
                            (js-release! root)
                            (raise c)])
                (when (and (car entry) (not (dom-attr root "ssr")))
                  (dom-render! root ((car entry) props)))
                (let* ([done (if (cdr entry) ((cdr entry) root props) #f)] [subs chezstro-subscriptions])
                  (set! chezstro-subscriptions #f)
                  (hashtable-set! chezstro-mounted uid (list root done subs))
                  'mounted)))))
        (define (chezstro-unmount! uid)
          (let ([m (hashtable-ref chezstro-mounted uid #f)])
            (when m
              (hashtable-delete! chezstro-mounted uid)
              (when (procedure? (cadr m)) ((cadr m)))
              (for-each js-unlisten! (caddr m))
              (js-release! (car m)))
            'unmounted)))))

  ;; src/islands/<name>.ss, or #f
  ;; chezstro-88b.5: the name exactly as the file is named, at the top of
  ;; src/islands/, as the build writes it out (lib/X or a case-insensitive
  ;; file system's match would render here and be missing in the browser)
  (define (scheme-island-source name)
    (let ([dir (src-path "islands")] [f (string-append (if (string? name) name "") ".ss")])
      (and (island-name? name) (file-directory? dir)
           (member f (directory-list dir))
           (file-regular? (path-join dir f))
           (path-join dir f))))

  (define (read-forms* file)
    (guard (c [#t (fail "~a: ~a" (relative file) (condition->string c))])
      (call-with-input-file file
        (lambda (p) (let loop ([acc '()]) (let ([x (read p)]) (if (eof-object? x) (reverse acc) (loop (cons x acc)))))))))
  (define (relative f)
    (let ([r (string-append (absolute (current-root)) "/")] [f (absolute f)])
      (if (string-prefix? r f) (substring f (string-length r) (string-length f)) f)))

  ;; which of render and mount the island defines: (values render? mount?)
  (define (scheme-island-parts file)
    (let* ([forms (read-forms* file)]
           [defines? (lambda (name)
                       (exists (lambda (f) (and (pair? f) (eq? (car f) 'define) (pair? (cdr f))
                                                (or (eq? (cadr f) name) (and (pair? (cadr f)) (eq? (car (cadr f)) name)))))
                               forms))])
      (unless (or (defines? 'render) (defines? 'mount))
        (fail "~a defines neither render nor mount: (define (render props) sxml) renders it, (define (mount root props) ...) makes it interactive"
              (relative file)))
      (values (defines? 'render) (defines? 'mount))))

  (define (cache-dir) (path-join (absolute (current-root)) ".chezstro-cache" "scheme-islands"))
  (define compile-lock (make-mutex))
  (define compiled (make-hashtable string-hash string=?))   ; key -> file, for this build

  (define (forms->string forms)
    (let-values ([(out get) (open-string-output-port)])
      (for-each (lambda (f) (write f out) (newline out)) forms)
      (get)))

  ;; source text -> cache-dir/<stem>.<hash>.pb, compiled by chez-wasm's CLI
  ;; unless it's there; older <stem>.*.pb go. key: what else, changed,
  ;; recompiles (the text of the files source includes)
  ;; chezstro-88b.5: dir, so an island named like the runtime has its own
  (define (compile-cached who dir stem key source)
    (let* ([home (require-chez-wasm who)]
           [hash (string-downcase
                   (hex (sha256 (string->utf8 (string-append source "\n" key "\n" (file-fingerprint (share home "scheme.boot"))))) 5))]
           [out (path-join dir (string-append stem "." hash ".pb"))])
      (with-mutex compile-lock
        (or (hashtable-ref compiled out #f)
            (begin
              (unless (file-regular? out)
                (mkdir-p dir)
                ;; chezstro-88b.5: this process's own names, and the module
                ;; renamed into place whole: a compile cut short leaves no module
                (let* ([tmp (string-append stem "." hash "." (unique-suffix))]
                       [src (path-join dir (string-append tmp ".ss"))]
                       [part (path-join dir (string-append tmp ".part"))]
                       [log (path-join dir (string-append tmp ".log"))])
                  (write-file-string src source)
                  (let ([status (system (format "cd ~a && exec ~a --boot ~a --boot ~a -e ~a >~a 2>&1"
                                                (shell-quote (absolute (current-root)))
                                                (shell-quote (path-join home "bin" "chez-wasm"))
                                                (shell-quote (share home "petite.boot")) (shell-quote (share home "scheme.boot"))
                                                (shell-quote (format "(compile-file ~s ~s)" src part))
                                                (shell-quote log)))])
                    (delete-file src)
                    (unless (and (eqv? status 0) (file-regular? part))
                      (when (file-exists? part) (delete-file part))
                      (let ([msg (string-replace-all (string-trim (compile-log log)) "\n" "\n  ")])
                        (delete-file log)
                        (fail "~a failed to compile with chez-wasm:\n  ~a" who msg)))
                    (delete-file log)
                    (rename-file part out)))
                (for-each (lambda (f)
                            (when (and (string-prefix? (string-append stem ".") f) (string-suffix? ".pb" f)
                                       (not (string=? (path-join dir f) out))
                                       (= (string-length f) (string-length (path-last* out))))
                              (guard (e [#t (void)]) (delete-file (path-join dir f)))))
                          (directory-list dir)))
              (hashtable-set! compiled out out)
              out)))))
  (define (path-last* p) (let ([s (path-split-segments p)]) (if (null? s) p (car (last-pair s)))))
  ;; the CLI's answer without its "compiling x with output to y" line
  (define (compile-log log)
    (let ([s (if (file-regular? log) (read-file-string log) "")])
      (string-join (filter (lambda (l) (not (or (string-prefix? "compiling " l) (string=? (string-trim l) ""))))
                           (string-split (if (string? s) s "") #\newline))
                   "\n")))

  ;; island name -> its compiled module: the island's file, wrapped so its
  ;; definitions are its own, registering render and mount
  (define (compile-scheme-island name)
    (let ([file (or (scheme-island-source name) (fail "no src/islands/~a.ss" name))])
      (let-values ([(render? mount?) (scheme-island-parts file)])
        (compile-cached
          (format "island ~a (src/islands/~a.ss)" name name) (cache-dir) name
          (read-file-string file)   ; its text: a change recompiles
          (forms->string
            `((let ()
                (include ,(absolute file))
                (chezstro-island-define! ,name ,(if render? 'render #f) ,(if mount? 'mount #f)))))))))

;; chezstro-88b.3
  ;; ------------------------------------------------------------ the server
  ;; Islands' render procedures run here, in Chez, with what they have in
  ;; the browser that isn't the DOM (prop). chezstro-88b.5: each island's
  ;; text gets an environment of its own, so not even a set! reaches
  ;; another island (copies get slower with each one made, but there's one
  ;; per version of an island, not per page)
  (define render-lock (make-mutex))
  (define renderers (make-hashtable string-hash string=?))   ; file text -> render, or #f

  ;; island name, props -> its SXML, or #f when it doesn't render
  (define (render-scheme-island name props)
    (let* ([file (or (scheme-island-source name) (fail "island ~a: no src/islands/~a.ss" name name))]
           [text (read-file-string file)]
           [render
            (with-mutex render-lock
              (if (hashtable-contains? renderers text)
                  (hashtable-ref renderers text #f)
                  (let-values ([(render? mount?) (scheme-island-parts file)])
                    (let ([r (and render?
                                  (guard (c [#t (fail "island ~a (src/islands/~a.ss) failed to load: ~a" name name (condition->string c))])
                                    (let ([e (copy-environment (scheme-environment) #t)])   ; chezstro-88b.5
                                      (for-each (lambda (f) (eval f e)) shared-forms)
                                      (eval `(let () ,@(read-forms* file) render) e))))])
                      (unless (or (not r) (procedure? r))
                        (fail "island ~a: render must be a procedure of props" name))
                      (hashtable-set! renderers text r)
                      r))))])
      (and render
           (guard (c [#t (fail "island ~a (src/islands/~a.ss): render failed: ~a" name name (condition->string c))])
             (render props)))))

  ;; props as the browser reads them back: Scheme data, written
  (define (scheme-props->string props)
    (define (datum? x)
      (cond [(pair? x) (and (datum? (car x)) (datum? (cdr x)))]
            [(vector? x) (for-all datum? (vector->list x))]
            [else (or (null? x) (string? x) (symbol? x) (boolean? x) (char? x) (bytevector? x)
                      (and (number? x) (exact? x)) (flonum? x))]))
    (unless (and (list? props) (datum? props))
      (fail "a Scheme island's props are a list of Scheme data (an alist like ((start . 5))), not ~s" props))
    (format "~s" props))

;; chezstro-88b.4
  ;; ------------------------------------------------------------ the build
  ;; Scheme islands: src/islands/<Name>.ss at the top of the folder
  (define (scheme-island-names)
    (let ([dir (src-path "islands")])
      (if (file-directory? dir)
          (map (lambda (f)
                 (let ([n (path-root f)])
                   ;; chezstro-88b.5: its name goes into a URL and a JavaScript string
                   (unless (island-name? n)
                     (fail "src/islands/~a: a Scheme island's name is letters, digits, - and _" f))
                   n))
               (filter (lambda (f) (and (string-suffix? ".ss" f) (file-regular? (path-join dir f))))
                       (directory-list dir)))
          '())))
  ;; chezstro-88b.5: as a server island's
  (define (island-name? s)
    (and (string? s) (> (string-length s) 0)
         (for-all (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\- #\_)))) (string->list s))))

  ;; End of a build: each island as _islands/<Name>.js, whose default export
  ;; is the URL of its compiled module beside it, and the runtime with the
  ;; adapter that boots it. Without chez-wasm nothing is written: pages that
  ;; hydrate a Scheme island have already said they need it.
  ;; other-source: name -> the island's JavaScript source, or #f
  ;; chezstro-88b.5: on-demand?, pages render per request, after the build:
  ;; any island may hydrate there, so chez-wasm can't be missing
  (define (emit-scheme-islands! out-dir other-source on-demand?)
    (let ([names (scheme-island-names)] [home (chez-wasm-home)])
      (when (and (not home) on-demand? (pair? names))
        (require-chez-wasm (format "src/islands/~a.ss (pages rendered on demand may hydrate it)" (car names))))
      (for-each (lambda (n)
                  (let ([other (other-source n)])
                    (when other
                      (fail "island ~a has more than one source: ~a.ss and ~a; keep one" n n (path-last* other)))))
                names)
      (when (and home (pair? names))
        (let ([support (compile-scheme-support)] [runtime (emit-scheme-runtime! out-dir home)])
          (let ([support-name (string-append "chezstro." (hash-of support) ".pb")])
            (copy-file support (path-join out-dir "_chezstro" "scheme" support-name))
            (write-file-string (path-join out-dir "_chezstro" "frameworks" "scheme.js")
                               (scheme-adapter-js (cons (cons "chezstro.pb" support-name) runtime))))
          (for-each
            (lambda (n)
              (let* ([pb (compile-scheme-island n)] [pb-name (path-last* pb)])
                (copy-file pb (path-join out-dir "_islands" pb-name))
                (write-file-string (path-join out-dir "_islands" (string-append n ".js"))
                                   (format "export default new URL('./~a', import.meta.url).href;\n" pb-name))))
            names)))))
  ;; cache-dir/<stem>.<hash>.pb -> hash
  (define (hash-of pb) (let* ([f (path-last* pb)] [parts (string-split f #\.)]) (list-ref parts (- (length parts) 2))))

  ;; _chezstro/frameworks/scheme.js: one Petite session for the page, booted
  ;; when its first Scheme island hydrates; an island's module loads once,
  ;; and again when dev hot reload brings another (an older one included:
  ;; the last loaded is the one registered)
  (define (scheme-adapter-js names)
    (define (at f) (string-append "../scheme/" (cdr (assoc f names))))
    (string-append
      "// chezstro: Scheme islands, hydrated by chez-wasm (Chez Scheme in WebAssembly)\n"
      "const at = (f) => new URL(f, import.meta.url).href;\n"
      "const check = (r, what) => { if (!r.ok) throw new Error(`${what}: ${r.value ?? r.diagnostic}`); return r; };\n"
      "let session;\n"
      "const boot = () => (session ??= (async () => {\n"
      "  const { bootSession } = await import(at('" (at "runtime.js") "'));\n"
      "  const s = await bootSession({ wasm: at('" (at "kernel.wasm") "'), petite: at('" (at "petite.boot") "'),\n"
      "    onCallback: (r) => { if (!r.ok) console.error('[chezstro] Scheme island:', r.value); } });\n"
      "  check(s.boot, 'chez-wasm did not boot');\n"
      "  check(await s.loadCompiled(at('" (at "chezstro.pb") "')), 'the Scheme island runtime');\n"
      "  return { s, modules: new Map() };   // island name -> [url, loading]\n"
      "})().catch((e) => { session = undefined; throw e; }));\n"
      "let next = 0;\n"
      "export default async (el, url) => {\n"
      "  const name = el.getAttribute('component');\n"
      "  const { s, modules } = await boot();\n"
      "  if (modules.get(name)?.[0] !== url) {\n"
      "    const loading = s.loadCompiled(url).then((r) => check(r, `island ${name}`));\n"
      "    modules.set(name, [url, loading]);\n"
      "    loading.catch(() => { if (modules.get(name)?.[1] === loading) modules.delete(name); });\n"
      "  }\n"
      "  await modules.get(name)[1];\n"
      "  const uid = String(++next);\n"
      "  el.setAttribute('data-chz-scheme', uid);\n"
      "  try { check(s.evaluate(`(chezstro-hydrate! \"${uid}\")`), `island ${name}`); }\n"
      "  catch (e) { el.removeAttribute('data-chz-scheme'); throw e; }   // chezstro-88b.5: it kept nothing\n"
      "  return () => { s.evaluate(`(chezstro-unmount! \"${uid}\")`); el.removeAttribute('data-chz-scheme'); };\n"
      "};\n"))

  ;; The page's extra script-src for its content-security policy: WebAssembly
  ;; compiles only with 'wasm-unsafe-eval', which a page that hydrates a
  ;; Scheme island needs. Only that page: under a policy the client router
  ;; loads every page whole, with its own.
  (define (wasm-script-sources html)
    (if (hydrates-scheme? html) '("'wasm-unsafe-eval'") '()))
  (define (hydrates-scheme? html)
    (let loop ([from 0])
      (let ([i (string-contains-from html "<chez-island " from)])
        (and i
             (let ([end (or (string-index-from html #\> i) (string-length html))])
               (or (and (string-contains (substring html i end) " framework=\"scheme\"") #t)
                   (loop end)))))))
  (define (string-contains-from s sub from)
    (let ([n (string-length s)] [m (string-length sub)])
      (let loop ([i from])
        (cond [(> (+ i m) n) #f]
              [(string=? (substring s i (+ i m)) sub) i]
              [else (loop (+ i 1))]))))

  ;; ffi.ss and the registry, compiled once for every island
  (define (compile-scheme-support)
    (let ([home (require-chez-wasm "the Scheme island runtime")])
      (compile-cached "the Scheme island runtime" (path-join (cache-dir) "runtime") "chezstro"
                      (read-file-string (share home "ffi.ss"))
                      (string-append (format "(include ~s)\n" (share home "ffi.ss"))
                                     (forms->string browser-forms)))))
  )
