#!chezscheme
;; chezstro-jvb
;; SXML -> HTML/XML serializer.
;;
;; Node grammar:
;;   "text" | 42             escaped text
;;   (tag (@ (attr val) ...) child ...)   element; attrs optional
;;   (*raw* "html" ...)      inserted verbatim
;;   (*comment* "text")      <!-- text -->
;;   (*doctype* "html")      <!DOCTYPE html>
;;   (node node ...)         fragment (list whose head is not a symbol)
;;   #f, '(), (void)         nothing
;; Attribute values: string, number, symbol, #t (bare attribute), #f (omitted),
;; or a list of those (joined with spaces, so class lists work).
(library (chezstro html)
  (export sxml->html sxml->xml html-escape attr-escape
          sxml-element? sxml-attrs sxml-children sxml-attr)
  (import (chezscheme) (chezstro util))

  (define void-elements
    '(area base br col embed hr img input link meta param source track wbr))

  (define raw-text-elements '(script style))

  (define (escape s attr?)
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

  (define (html-escape s) (escape s #f))
  (define (attr-escape s) (escape s #t))

  (define (sxml-element? x) (and (pair? x) (symbol? (car x))))

  (define (sxml-attrs node)
    (if (and (pair? (cdr node)) (pair? (cadr node)) (eq? (car (cadr node)) '@))
        (cdr (cadr node))
        '()))

  (define (sxml-children node)
    (if (and (pair? (cdr node)) (pair? (cadr node)) (eq? (car (cadr node)) '@))
        (cddr node)
        (cdr node)))

  ;; Value of attribute name (a symbol) on node, or default.
  (define sxml-attr
    (case-lambda
      [(node name) (sxml-attr node name #f)]
      [(node name default)
       (let ([a (assq name (sxml-attrs node))])
         (cond [(not a) default]
               [(null? (cdr a)) #t]
               [else (cadr a)]))]))

  (define (value->string v)
    (cond [(string? v) v]
          [(number? v) (number->string v)]
          [(symbol? v) (symbol->string v)]
          [(char? v) (string v)]
          [(list? v) (string-join (map value->string (filter (lambda (x) x) v)) " ")]
          [else (format "~a" v)]))

  (define (render-attrs attrs out)
    (for-each
      (lambda (a)
        (let ([name (symbol->string (car a))]
              [val (if (null? (cdr a)) #t (cadr a))])
          (cond
            [(eq? val #f) (void)]
            [(eq? val #t) (put-char out #\space) (put-string out name)]
            [else
             (put-char out #\space)
             (put-string out name)
             (put-string out "=\"")
             (put-string out (attr-escape (value->string val)))
             (put-char out #\")])))
      attrs))

  (define (render node out xml? raw-text?)
    (cond
      [(or (not node) (null? node) (eq? node (void))) (void)]
      [(string? node) (put-string out (if raw-text? node (html-escape node)))]
      [(number? node) (put-string out (number->string node))]
      [(char? node) (put-string out (html-escape (string node)))]
      [(symbol? node) (put-string out (html-escape (symbol->string node)))]
      [(sxml-element? node)
       (case (car node)
         [(*raw*) (for-each (lambda (s) (put-string out (value->string s))) (cdr node))]
         [(*comment*)
          (put-string out "<!--")
          (for-each (lambda (s) (put-string out (value->string s))) (cdr node))
          (put-string out "-->")]
         [(*doctype*)
          (put-string out "<!DOCTYPE ")
          (put-string out (if (pair? (cdr node)) (value->string (cadr node)) "html"))
          (put-string out ">")]
         [(@) (void)] ; stray attribute list
         [else
          (let ([tag (symbol->string (car node))]
                [children (sxml-children node)])
            (put-char out #\<)
            (put-string out tag)
            (render-attrs (sxml-attrs node) out)
            (cond
              [(and (not xml?) (memq (car node) void-elements))
               (put-char out #\>)]
              [(and xml? (null? children))
               (put-string out "/>")]
              [else
               (put-char out #\>)
               (let ([raw? (and (not xml?) (memq (car node) raw-text-elements) #t)])
                 (for-each (lambda (c) (render c out xml? raw?)) children))
               (put-string out "</")
               (put-string out tag)
               (put-char out #\>)]))])]
      [(pair? node) (for-each (lambda (c) (render c out xml? raw-text?)) node)]
      [else (put-string out (html-escape (value->string node)))]))

  ;; A document whose root element is `html` gets a doctype automatically.
  (define (sxml->html node)
    (let-values ([(out get) (open-string-output-port)])
      (when (and (sxml-element? node) (eq? (car node) 'html))
        (put-string out "<!DOCTYPE html>"))
      (render node out #f #f)
      (get)))

  (define (sxml->xml node)
    (let-values ([(out get) (open-string-output-port)])
      (put-string out "<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
      (render node out #t #f)
      (get)))
  )
