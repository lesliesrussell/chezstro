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
          file-fingerprint)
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

  (define (reset-scheme-islands!) (void))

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
  )
