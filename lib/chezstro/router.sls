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
          route-fill route-output-path route-url)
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
  )
