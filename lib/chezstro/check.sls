#!chezscheme
;; chezstro-s5o
;; `chezstro check`: build the site into a scratch directory (content schemas
;; and page errors fail the build), then audit the generated HTML:
;;   - internal links / src / srcset pointing at files the build did not emit
;;   - #fragment links to ids that do not exist on the target page
;;   - <img> without an alt attribute
;;   - duplicate ids within a page
;; Nothing is written to out-dir; the scratch build is deleted afterwards.
(library (chezstro check)
  (export check-site check-output-dir problem-file problem-message
          scan-tags decode-entities)
  (import (chezscheme) (chezstro util) (chezstro build) (chezstro context) (chezstro router)
          (only (chezstro i18n) i18n-fallback-path))   ; chezstro-cgd

  (define-record-type problem (fields file message))

  ;; ------------------------------------------------------------ HTML scan

  (define (decode-entities s)
    (if (not (string-index s #\&))
        s
        (let loop ([s s] [pairs '(("&quot;" . "\"") ("&#39;" . "'") ("&#x27;" . "'") ("&lt;" . "<") ("&gt;" . ">") ("&amp;" . "&"))])
          (if (null? pairs) s (loop (string-replace-all s (caar pairs) (cdar pairs)) (cdr pairs))))))

  ;; -> list of (tagname-symbol . attrs-alist), skipping comments and the
  ;; bodies of script/style/textarea.
  (define (scan-tags html)
    (let ([n (string-length html)] [lower (string-downcase html)])
      (define (skip-ws i) (if (and (< i n) (char-whitespace? (string-ref html i))) (skip-ws (+ i 1)) i))
      (define (name-end i)
        (if (and (< i n) (let ([c (string-ref html i)])
                            (not (or (char-whitespace? c) (memv c '(#\> #\/ #\=))))))
            (name-end (+ i 1))
            i))
      (define (parse-attrs i acc)
        ;; -> (values attrs end-after->)
        (let ([i (skip-ws i)])
          (cond
            [(>= i n) (values (reverse acc) n)]
            [(char=? (string-ref html i) #\>) (values (reverse acc) (+ i 1))]
            [(char=? (string-ref html i) #\/) (parse-attrs (+ i 1) acc)]
            [else
             (let* ([ne (name-end i)]
                    [ne (if (= ne i) (+ i 1) ne)]
                    [name (string->symbol (string-downcase (substring html i ne)))]
                    [j (skip-ws ne)])
               (if (and (< j n) (char=? (string-ref html j) #\=))
                   (let* ([k (skip-ws (+ j 1))]
                          [q (and (< k n) (memv (string-ref html k) '(#\" #\')) (string-ref html k))]
                          [vend (if q
                                    (or (string-index-from html q (+ k 1)) n)
                                    (let f ([m k]) (if (and (< m n) (not (char-whitespace? (string-ref html m)))
                                                            (not (char=? (string-ref html m) #\>)))
                                                       (f (+ m 1)) m)))]
                          [v (decode-entities (substring html (if q (+ k 1) k) vend))])
                     (parse-attrs (if q (min n (+ vend 1)) vend) (cons (cons name v) acc)))
                   (parse-attrs j (cons (cons name "") acc))))])))
      (let loop ([i 0] [acc '()])
        (let ([lt (string-index-from html #\< i)])
          (cond
            [(or (not lt) (>= (+ lt 1) n)) (reverse acc)]
            [(string-prefix? "!--" (substring html (+ lt 1) (min n (+ lt 4))))
             (let ([e (string-contains-from html "-->" (+ lt 4))]) (loop (if e (+ e 3) n) acc))]
            [(char-alphabetic? (string-ref html (+ lt 1)))
             (let* ([ne (name-end (+ lt 1))]
                    [tag (string->symbol (string-downcase (substring html (+ lt 1) ne)))])
               (let-values ([(attrs end) (parse-attrs ne '())])
                 (let ([end (if (memq tag '(script style textarea))
                                (let ([close (string-contains-from lower (format "</~a" tag) end)])
                                  (or close n))
                                end)])
                   (loop end (cons (cons tag attrs) acc)))))]
            [else (loop (+ lt 1) acc)])))))

  (define (string-contains-from s sub start)
    (let ([r (string-contains (substring s start (string-length s)) sub)])
      (and r (+ r start))))

  ;; ------------------------------------------------------------ URLs

  (define (has-scheme? u)
    (let loop ([i 0])
      (and (< i (string-length u))
           (let ([c (string-ref u i)])
             (cond [(char=? c #\:) (> i 0)]
                   [(or (char-alphabetic? c) (char-numeric? c) (memv c '(#\+ #\- #\.))) (loop (+ i 1))]
                   [else #f])))))

  ;; Resolve "a/../b" style segments against a directory URL path.
  (define (normalize-path p)
    (let loop ([segs (string-split p #\/)] [out '()])
      (cond
        [(null? segs)
         (string-append "/" (string-join (reverse out) "/")
                        (if (and (pair? out) (string-suffix? "/" p)) "/" ""))]
        [(member (car segs) '("" ".")) (loop (cdr segs) out)]
        [(string=? (car segs) "..") (loop (cdr segs) (if (pair? out) (cdr out) out))]
        [else (loop (cdr segs) (cons (car segs) out))])))

  ;; page-url: the URL path of the page (e.g. "/blog/a/"); u: an attribute
  ;; value. -> (values path fragment raw) for internal links, or
  ;; (values #f #f #f). chezstro-drk: raw, the path before normalizing
  ;; when it has an empty segment (//), which normalizing would hide; else #f
  (define (internal-target page-url u site)
    (let* ([u (string-trim u)]
           [u (if (and site (> (string-length site) 0) (string-prefix? (strip-trailing-slash site) u)
                       (let ([rest (substring u (string-length (strip-trailing-slash site)) (string-length u))])
                         (or (string=? rest "") (memv (string-ref rest 0) '(#\/ #\? #\#)))))
                  (let ([rest (substring u (string-length (strip-trailing-slash site)) (string-length u))])
                    (if (string=? rest "") "/" rest))
                  u)])
      (cond
        [(or (string=? u "") (string-prefix? "//" u) (has-scheme? u)) (values #f #f #f)]
        [else
         (let* ([hash (string-index u #\#)]
                [frag (and hash (substring u (+ hash 1) (string-length u)))]
                [u (if hash (substring u 0 hash) u)]
                [q (string-index u #\?)]
                [u (if q (substring u 0 q) u)]
                [path (cond [(string=? u "") page-url]
                            [(string-prefix? "/" u) u]
                            [else (string-append (page-dir page-url) u)])])
           (values (normalize-path (percent-decode path)) (and frag (percent-decode frag))
                   (and (string-contains (percent-decode path) "//") (percent-decode path))))])))   ; chezstro-drk, chezstro-zeh

  (define (strip-trailing-slash s)
    (if (and (> (string-length s) 1) (string-suffix? "/" s)) (substring s 0 (- (string-length s) 1)) s))

  (define (page-dir url)
    (if (string-suffix? "/" url)
        url
        (let loop ([i (- (string-length url) 1)])
          (cond [(< i 0) "/"]
                [(char=? (string-ref url i) #\/) (substring url 0 (+ i 1))]
                [else (loop (- i 1))]))))

  ;; URL of an output file relative to out-dir.
  (define (file->url rel)
    (cond [(string=? rel "index.html") "/"]
          [(string-suffix? "/index.html" rel) (string-append "/" (substring rel 0 (- (string-length rel) 10)))]
          [else (string-append "/" rel)]))

  ;; ------------------------------------------------------------ audit

  ;; Audit an already-built directory. base: the site's base path ("/" or
  ;; "/docs"); site: the configured site URL or #f.
  ;; on-demand?: optional predicate on base-less paths served per request
  ;; (chezstro-px0); such links are not broken.
  (define (check-output-dir out-dir base site . maybe-on-demand)
    (let* ([files (filter (lambda (r) (not (string=? (path-last r) ".chezstro-output"))) (directory-walk out-dir))]
           [file-set (let ([h (make-hashtable string-hash string=?)]) (for-each (lambda (f) (hashtable-set! h f #t)) files) h)]
           [html-files (filter (lambda (f) (or (string-suffix? ".html" f) (string-suffix? ".htm" f))) files)]
           [tags-of (make-hashtable string-hash string=?)]
           [ids-of (make-hashtable string-hash string=?)]
           [base (strip-trailing-slash (if (string? base) base "/"))]
           [problems '()])
      (define (under-base? path)
        (or (string=? base "/") (string=? path base) (string-prefix? (string-append base "/") path)))
      (define (problem! file fmt . args) (set! problems (cons (make-problem file (apply format fmt args)) problems)))
      ;; url path (with base) -> output-relative file, or #f
      (define (resolve path)
        (let ([p (cond [(string=? base "/") path]
                       [(string=? path base) "/"]
                       [(string-prefix? (string-append base "/") path) (substring path (string-length base) (string-length path))]
                       [else #f])])
          (and p
               (let* ([rel (substring p 1 (string-length p))]
                      [rel (strip-trailing-slash-rel rel)])
                 (find (lambda (c) (hashtable-ref file-set c #f))
                       (if (string=? rel "")
                           '("index.html")
                           (list rel (string-append rel "/index.html") (string-append rel ".html"))))))))
      (for-each
        (lambda (f)
          (let* ([tags (scan-tags (read-file-string (path-join out-dir f)))]
                 [ids (make-hashtable string-hash string=?)])
            (hashtable-set! tags-of f tags)
            (for-each (lambda (t)
                        (let ([id (or (alist-ref (cdr t) 'id) (and (eq? (car t) 'a) (alist-ref (cdr t) 'name)))])
                          (when (and id (not (string=? id "")))
                            (when (and (hashtable-ref ids id #f) (alist-ref (cdr t) 'id))
                              (problem! f "duplicate id \"~a\"" id))
                            (hashtable-set! ids id #t))))
                      tags)
            (hashtable-set! ids-of f ids)))
        html-files)
      (for-each
        (lambda (f)
          (let ([page-url (let ([u (file->url f)]) (if (string=? base "/") u (string-append base u)))]
                [refresh? (exists (lambda (t) (and (eq? (car t) 'meta)
                                                   (equal? (string-downcase (alist-ref (cdr t) 'http-equiv "")) "refresh")))
                                  (hashtable-ref tags-of f '()))])
            (for-each
              (lambda (t)
                (let ([tag (car t)] [attrs (cdr t)])
                  (when (and (eq? tag 'img) (not (assq 'alt attrs)))
                    (problem! f "<img src=\"~a\"> has no alt attribute" (alist-ref attrs 'src "")))
                  (for-each
                    (lambda (u)
                      (let-values ([(path frag raw) (internal-target page-url u site)])
                        ;; chezstro-hxn: a base-less link to one of our pages is a mistake
                        (when (and path (not (under-base? path)) (resolve (string-append base path)))
                          (problem! f "link ~a is missing the base ~a (did you mean ~a?)" u base (string-append base path)))
                        (when (and path (under-base? path))   ; chezstro-xm6: other paths are not ours
                          (let ([target (resolve path)])
                            (cond
                              ;; chezstro-drk, chezstro-zeh: a built file answers //; the
                              ;; on-demand predicate gets it as written (routes collapse
                              ;; //, locale fallbacks refuse it, as the server does)
                              [(and (not target) (pair? maybe-on-demand)
                                    (let ([p (if (and raw (under-base? raw)
                                                       (not (exists (lambda (s) (member s '("." ".."))) (string-split raw #\/))))
                                                  raw path)])
                                      ((car maybe-on-demand) (if (string=? base "/") p
                                                                 (let ([r (substring p (string-length base) (string-length p))])
                                                                   (if (string=? r "") "/" r))))))
                               (void)]
                              [(and (not target) raw) (problem! f "broken link ~a (write it with one /)" u)]
                              [(not target) (problem! f "broken link ~a" u)]
                              [(and frag (not (string=? frag "")) (not (string=? frag "top"))
                                    (hashtable-ref ids-of target #f)
                                    (not (hashtable-ref (hashtable-ref ids-of target #f) frag #f)))
                               (problem! f "link ~a: no id \"~a\" on ~a" u frag (file->url target))])))))
                    (link-values tag attrs))))
              ;; chezstro-xm6: redirect pages are checked too (their link is the destination)
              (begin refresh? (hashtable-ref tags-of f '())))))
        html-files)
      (reverse problems)))

  (define (strip-trailing-slash-rel rel)
    (if (string-suffix? "/" rel) (substring rel 0 (- (string-length rel) 1)) rel))

  ;; URL-valued attributes worth checking for a tag.
  (define (link-values tag attrs)
    (define (get k) (let ([v (alist-ref attrs k)]) (if v (list v) '())))
    ;; chezstro-xm6: HTML srcset grammar: a URL runs to whitespace (it may
    ;; contain commas); its descriptor runs to the next comma.
    (define (srcset k)
      (let ([v (alist-ref attrs k)])
        (if (not v)
            '()
            (let ([n (string-length v)])
              (let loop ([i 0] [acc '()])
                (let skip ([i i])
                  (cond
                    [(>= i n) (reverse acc)]
                    [(or (char-whitespace? (string-ref v i)) (char=? (string-ref v i) #\,)) (skip (+ i 1))]
                    [else
                     (let* ([e (let f ([j i]) (if (and (< j n) (not (char-whitespace? (string-ref v j)))) (f (+ j 1)) j))]
                            [url (let ([u (substring v i e)])
                                   (if (string-suffix? "," u) (substring u 0 (- (string-length u) 1)) u))]
                            [next (if (string-suffix? "," (substring v i e))
                                      e
                                      (let f ([j e]) (cond [(>= j n) n] [(char=? (string-ref v j) #\,) (+ j 1)] [else (f (+ j 1))])))])
                       (loop next (cons url acc)))])))))))
    (case tag
      [(a area) (get 'href)]
      [(link) (if (member (alist-ref attrs 'rel "") '("canonical" "alternate" "preconnect" "dns-prefetch")) '() (get 'href))]
      [(img) (append (get 'src) (srcset 'srcset))]
      [(source) (append (get 'src) (srcset 'srcset))]
      [(script iframe audio video track embed) (get 'src)]
      [else '()]))

  ;; Build root into <root>/.chezstro-cache/check, audit, delete.
  ;; -> (values problems page-count)
  ;; chezstro-2tg.7: a build that failed, with what the source check found
  (define-record-type static-failure (fields problems))

  (define (check-site root)
    (guard (c [(static-failure? c) (values (static-failure-problems c) 0)])
      (check-site* root)))

  (define (check-site* root)
    (let ([scratch (path-join root ".chezstro-cache" "check")])
      (dynamic-wind
        void
        (lambda ()
          ;; chezstro-2tg.7: what reading the source finds, from the build's
          ;; project; when the build fails, from a project opened for it
          (define (statics-of p)
            (map (lambda (fp) (make-problem (car fp) (cdr fp)))
                 (with-project p (lambda () (static-problems p)))))
          (let* ([r (guard (c [#t (let ([statics (guard (c2 [#t '()])
                                                   (statics-of (parameterize ([build-out-dir-override scratch]) (open-project root #f))))])
                                    (if (pair? statics)
                                        (raise (make-static-failure
                                                 (append statics (list (make-problem "build" (string-append "the build failed:\n  " (condition->string c)))))))
                                        (raise c)))])
                      (parameterize ([build-out-dir-override scratch]) (build-site root)))]
                 [statics (statics-of (build-result-project r))]
                 [config (load-config root)]
                 [base (alist-ref config 'base "/")]
                 [site (alist-ref config 'site #f)])
            (values (append
                      statics
                      (check-output-dir scratch base (and (string? site) site)
                                      ;; chezstro-px0
                                      (let ([fmt (let ([f (alist-ref config 'format 'directory)]) (if (string? f) (string->symbol f) f))])
                                        (lambda (path)
                                          (let ([on-demand? (lambda (p) (exists (lambda (rt) (route-match rt p fmt)) (build-result-on-demand r)))])
                                            (or (on-demand? path)
                                                ;; chezstro-cgd: the server sends it to the fallback locale's page
                                                ;; (pages only, as the server's fallback)
                                                (and (parameterize ([current-config config])
                                                       (i18n-fallback-path path (lambda (p) (exists (lambda (rt) (and (eq? (route-kind rt) 'page) (route-match rt p fmt)))
                                                                                                    (build-result-on-demand r)))))
                                                     #t)))))))
                    (length (build-result-pages r)))))
        ;; chezstro-xm6: only delete what a build created (marker present)
        (lambda () (when (file-exists? (path-join scratch ".chezstro-output")) (remove-tree scratch)))))))
