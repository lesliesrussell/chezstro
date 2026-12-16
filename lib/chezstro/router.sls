#!chezscheme
;; chezstro-jvb
;; File-based routing for src/pages, following Astro's conventions:
;;
;;   index.ss            -> /                 (dist/index.html)
;;   about.ss | about.md -> /about/           (dist/about/index.html)
;;   blog/[slug].ss      -> /blog/:slug/      (needs get-static-paths)
;;   docs/[...path].ss   -> /docs/*           (rest param; may be "" or "a/b")
;;   404.ss              -> dist/404.html
;;   rss.xml.ss          -> /rss.xml          (endpoint: returns a string or XML SXML)
;;   _draft.ss, _lib/    -> ignored (underscore prefix)
(library (chezstro router)
  (export make-route route? route-file route-kind route-segments route-dynamic?
          route-param-names file->route discover-routes
          route-fill route-output-path route-url
          route-match sort-routes-for-matching)  ; chezstro-px0
  (import (chezscheme) (chezstro util))

  ;; kind: 'page (.ss producing HTML), 'markdown (.md), 'endpoint (.ss with an
  ;; inner extension), 'html (.html copied through).
  (define-record-type route
    (fields file kind segments dynamic?))

  (define (strip-ext name ext) (substring name 0 (- (string-length name) (string-length ext))))

  (define (file->route rel)
    (let* ([segs (path-split-segments rel)]
           [dirs (list-head segs (- (length segs) 1))]
           [base (list-ref segs (- (length segs) 1))])
      (cond
        [(exists (lambda (s) (string-prefix? "_" s)) segs) #f]
        [(string-prefix? "." base) #f]
        [else
         (let-values ([(kind name)
                       (cond
                         [(string-suffix? ".md" base) (values 'markdown (strip-ext base ".md"))]
                         ;; chezstro-kzs
                         [(string-suffix? ".mdx" base) (values 'markdown (strip-ext base ".mdx"))]
                         [(string-suffix? ".mdoc" base) (values 'markdown (strip-ext base ".mdoc"))]   ; chezstro-2tg.6
                         [(string-suffix? ".html" base) (values 'html (strip-ext base ".html"))]
                         [(string-suffix? ".ss" base)
                          ;; rss.xml.ss is an endpoint; [...rest].ss is not
                          (let ([n (strip-ext base ".ss")])
                            (if (string-index (strip-brackets n) #\.) (values 'endpoint n) (values 'page n)))]
                         [else (values #f #f)])])
           (and kind
                (let ([segments (if (and (string=? name "index") (not (eq? kind 'endpoint)))
                                    dirs
                                    (append dirs (list name)))])
                  (make-route rel kind segments (exists (lambda (s) (string-index s #\[)) segments)))))])))

  (define (strip-brackets s)
    (let loop ([cs (string->list s)] [depth 0] [acc '()])
      (cond [(null? cs) (list->string (reverse acc))]
            [(char=? (car cs) #\[) (loop (cdr cs) (+ depth 1) acc)]
            [(char=? (car cs) #\]) (loop (cdr cs) (max 0 (- depth 1)) acc)]
            [(> depth 0) (loop (cdr cs) depth acc)]
            [else (loop (cdr cs) depth (cons (car cs) acc))])))

  (define (discover-routes pages-dir)
    (filter (lambda (x) x) (map file->route (directory-walk pages-dir))))

  ;; Parse a segment template into parts: strings and (param . name) / (rest . name).
  (define (segment-parts seg)
    (let loop ([i 0] [acc '()])
      (let ([open (string-index-from seg #\[ i)])
        (if (not open)
            (reverse (if (< i (string-length seg)) (cons (substring seg i (string-length seg)) acc) acc))
            (let ([close (string-index-from seg #\] open)])
              (unless close (error 'router "unclosed [ in route segment" seg))
              (let* ([inner (substring seg (+ open 1) close)]
                     [part (if (string-prefix? "..." inner)
                               (cons 'rest (string->symbol (substring inner 3 (string-length inner))))
                               (cons 'param (string->symbol inner)))]
                     [acc (if (> open i) (cons (substring seg i open) acc) acc)])
                (loop (+ close 1) (cons part acc))))))))

  (define (route-param-names route)
    (apply append
           (map (lambda (seg) (map cdr (filter pair? (segment-parts seg)))) (route-segments route))))

  (define (param->string v)
    (cond [(string? v) v] [(number? v) (number->string v)] [(symbol? v) (symbol->string v)]
          [(not v) ""] [else (format "~a" v)]))

  ;; Concrete path segments for params (alist symbol -> value). Params may
  ;; not climb out of the output directory.
  (define (route-fill route params)
    (let ([segs (route-fill* route params)])
      (when (exists (lambda (s) (or (member s '("." "..")) (exists (lambda (c) (char<? c #\space)) (string->list s)))) segs)
        (error 'router (format "~a: params ~s produce an unsafe path" (route-file route) params)))
      segs))

  (define (route-fill* route params)
    (filter (lambda (s) (not (string=? s "")))
            (apply append
                   (map (lambda (seg)
                          (let ([s (apply string-append
                                          (map (lambda (part)
                                                 (if (pair? part)
                                                     (let ([v (assq (cdr part) params)])
                                                       (unless (or v (eq? (car part) 'rest))
                                                         (error 'router (format "~a: missing param ~a" (route-file route) (cdr part))))
                                                       (param->string (and v (cdr v))))
                                                     part))
                                               (segment-parts seg)))])
                            ;; a rest param may expand to several segments
                            (path-split-segments s)))
                        (route-segments route)))))

  ;; Output file path relative to the out dir. format: 'directory or 'file.
  (define (route-output-path route params format)
    (let ([segs (route-fill route params)])
      (case (route-kind route)
        [(endpoint) (string-join segs "/")]
        [else
         (cond
           [(null? segs) "index.html"]
           [(and (= (length segs) 1) (member (car segs) '("404" "500"))) (string-append (car segs) ".html")]
           [(eq? format 'file) (string-append (string-join segs "/") ".html")]
           [else (string-append (string-join segs "/") "/index.html")])])))

  (define (route-url route params format)
    (let ([segs (route-fill route params)])
      (case (route-kind route)
        [(endpoint) (string-append "/" (string-join segs "/"))]
        [else
         (cond
           [(null? segs) "/"]
           [(and (= (length segs) 1) (member (car segs) '("404" "500"))) (string-append "/" (car segs) ".html")]
           [(eq? format 'file) (string-append "/" (string-join segs "/") ".html")]
           [else (string-append "/" (string-join segs "/") "/")])])))
    ;; chezstro-px0
  ;; A base-less request path -> params alist (symbol -> string) when the
  ;; route matches it, else #f. Used to render on-demand routes.
  (define (route-match route path format)
    (let ([p (cond
               [(eq? (route-kind route) 'endpoint) path]
               [(and (eq? format 'file) (not (string=? path "/")))
                (and (string-suffix? ".html" path) (substring path 0 (- (string-length path) 5)))]
               [else path])])
      (and p
           (let ([segs (path-split-segments p)])
             (and (not (exists (lambda (s) (member s '("." "..")) ) segs))
                  (match-segments (map segment-parts (route-segments route)) segs '()))))))

  (define (match-segments templates segs acc)
    (cond
      [(null? templates) (and (null? segs) (reverse acc))]
      [(and (= (length (car templates)) 1) (pair? (caar templates)) (eq? (car (caar templates)) 'rest))
       ;; [...rest] takes 0..n segments; prefer the longest
       (let ([name (cdr (caar templates))])
         (let try ([k (length segs)])
           (and (>= k 0)
                (or (match-segments (cdr templates) (list-tail segs k)
                                    (cons (cons name (string-join (list-head segs k) "/")) acc))
                    (try (- k 1))))))]
      [(null? segs) #f]
      [else
       (let ([m (match-one (car templates) (car segs))])
         (and m (match-segments (cdr templates) (cdr segs) (append m acc))))]))

  ;; One segment against its parts: literal text with at most one param.
  (define (match-one parts seg)
    (let ([params (filter pair? parts)])
      (cond
        [(null? params) (and (string=? (apply string-append parts) seg) '())]
        [(> (length params) 1) #f]
        [else
         (let* ([idx (let loop ([ps parts] [i 0]) (if (pair? (car ps)) i (loop (cdr ps) (+ i 1))))]
                [prefix (apply string-append (list-head parts idx))]
                [suffix (apply string-append (list-tail parts (+ idx 1)))]
                [n (string-length seg)])
           (and (> n (+ (string-length prefix) (string-length suffix)))
                (string-prefix? prefix seg) (string-suffix? suffix seg)
                (list (cons (cdr (car params))
                            (substring seg (string-length prefix) (- n (string-length suffix)))))))])))

  ;; Static routes first, then fewer params, rest params last.
  (define (sort-routes-for-matching routes)
    (define (score r)
      (let ([parts (apply append (map segment-parts (route-segments r)))])
        (+ (* 100 (length (filter (lambda (p) (and (pair? p) (eq? (car p) 'rest))) parts)))
           (length (filter pair? parts)))))
    (list-sort (lambda (a b) (< (score a) (score b))) routes))
  )
