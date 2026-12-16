#!chezscheme
;; chezstro-jvb
;; Everything visible to pages, layouts, components and content config.
;; Page environments are (chezscheme) + (chezstro api).
(library (chezstro api)
  (export
    ;; components & islands
    define-component register-component! prop-ref
    ;; content collections
    define-collection get-collection get-entry
    entry? entry-collection entry-id entry-slug entry-data entry-body entry-file
    entry-ref render-entry entry-headings entry-draft?
    glob file fetch-text fetch-json reference? reference-collection reference-id get-entries  ; chezstro-pfu.6
    live-loader get-live-collection get-live-entry  ; chezstro-ui2.11
    rss-feed  ; chezstro-ui2.10
    ;; page context
    param prop current-url current-file static-path config-ref dev-mode? paginate
    href site-url
    ;; on-demand rendering (chezstro-px0)
    request-method request-path request-url request-query request-header request-cookie
    request-form request-body set-status! set-header! set-cookie! response redirect on-demand? url-encode
    stream-response   ; chezstro-2tg.8
    ;; middleware (chezstro-pfu.1)
    sequence local-ref local-set! locals response? response-status response-body response-headers response-with-header
    ;; actions (chezstro-pfu.2)
    define-action action-error action-result action-url action-endpoint
    ;; sessions (chezstro-pfu.3)
    session-get session-set! session-delete! session-keys session-id session-regenerate! session-destroy!
    ;; typed environment variables (chezstro-pfu.5)
    env-get
    ;; integrations (chezstro-x8u)
    integration
    ;; i18n (chezstro-dx4)
    current-locale locale-url i18n-locales i18n-default-locale strip-locale
    ;; images (chezstro-7n4)
    image-url image-size
    ;; processed stylesheets (chezstro-ui2.1)
    stylesheet-url script-url   ; chezstro-ui2.2
    ;; syntax highlighting (chezstro-9yf)
    highlight-code code-block
    ;; rendering helpers
    raw md md-inline class-list json->string sxml->html sxml-text markdown-headings
    sxml-attrs sxml-attr sxml-children  ; chezstro-x8u: for transform hooks
    ;; data helpers
    alist-ref alist-ref* sort-by take format-date slugify
    string-prefix? string-suffix? string-contains string-split string-join
    string-trim string-replace-all read-file-string src-path
    path-join write-file-string directory-walk)  ; chezstro-x8u: for integrations
  (import (chezscheme)
          (chezstro util) (chezstro html) (chezstro json) (chezstro markdown)
          (chezstro context) (chezstro components) (chezstro content) (chezstro images) (chezstro highlight)
          (chezstro i18n) (chezstro integrations)
          (chezstro request)
          (chezstro session)  ; chezstro-pfu.3
          (chezstro actions)  ; chezstro-pfu.2
          (chezstro env)  ; chezstro-pfu.5
          (only (chezstro assets) stylesheet-url script-url))  ; chezstro-ui2.1, chezstro-ui2.2

  (define (page-or-fail who)
    (or (current-page) (error who "only available while rendering a page")))

  (define param
    (case-lambda
      [(key) (param key #f)]
      [(key default) (alist-ref (page-info-params (page-or-fail 'param)) key default)]))

  (define prop
    (case-lambda
      [(key) (prop key #f)]
      [(key default) (alist-ref (page-info-props (page-or-fail 'prop)) key default)]))

  (define (current-url) (page-info-url (page-or-fail 'current-url)))
  (define (current-file) (page-info-file (page-or-fail 'current-file)))
  (define (dev-mode?) (current-dev?))

  ;; Element of get-static-paths' result.
  (define static-path
    (case-lambda
      [(params) (static-path params '())]
      [(params props) `((params . ,params) (props . ,props))]))

  ;; chezstro-6a7
  ;; (paginate items page-size [extra-params] [extra-props]) inside
  ;; get-static-paths of a route with a `page` param. With [...page] the first
  ;; page is the bare route (/blog/), later ones /blog/2/; with [page] every
  ;; page is numbered (/blog/1/). Each page gets the prop `page`:
  ;;   ((data . items-on-this-page) (start . i) (end . j) (size . n)
  ;;    (total . count) (current-page . k) (last-page . m)
  ;;    (url . ((current . u) (prev . u|#f) (next . u|#f) (first . u) (last . u))))
  (define paginate
    (case-lambda
      [(items size) (paginate items size '() '())]
      [(items size extra-params) (paginate items size extra-params '())]
      [(items size extra-params extra-props)
       (let ([route (or (current-route) (error 'paginate "call paginate inside get-static-paths"))])
         (unless (and (integer? size) (exact? size) (> size 0)) (error 'paginate "page size must be a positive exact integer" size))
         (let* ([file (car route)]
                [rest? (and (string-contains file "[...page]") #t)]
                [_ (unless (or rest? (string-contains file "[page]"))
                     (error 'paginate (format "~a has no [page] or [...page] parameter" file)))]
                [total (length items)]
                [last-page (max 1 (quotient (+ total size -1) size))]
                [param-of (lambda (k) (if (and rest? (= k 1)) "" (number->string k)))]
                [url-of (lambda (k) (href ((cdr route) (cons (cons 'page (param-of k)) extra-params))))])
           (let loop ([k 1] [rest items] [acc '()])
             (if (> k last-page)
                 (reverse acc)
                 (let* ([n (min size (length rest))]
                        [data (list-head rest n)]
                        [start (* (- k 1) size)]
                        [page `((data . ,data) (start . ,start) (end . ,(max start (- (+ start n) 1)))
                                (size . ,size) (total . ,total) (current-page . ,k) (last-page . ,last-page)
                                (url . ((current . ,(url-of k))
                                        (prev . ,(and (> k 1) (url-of (- k 1))))
                                        (next . ,(and (< k last-page) (url-of (+ k 1))))
                                        (first . ,(url-of 1))
                                        (last . ,(url-of last-page)))))])
                   (loop (+ k 1) (list-tail rest n)
                         (cons (static-path (cons (cons 'page (param-of k)) extra-params)
                                            (cons (cons 'page page) extra-props))
                               acc)))))))]))

  ;; Prefix an absolute path with the configured base ("/" by default).
  ;; chezstro-dx4
  ;; Locale of the page being rendered (#f when i18n is not configured).
  (define (current-locale) (url-locale (current-url)))

  ;; Base-aware URL of path in locale; without path, the current page in
  ;; that locale (for language switchers).
  (define locale-url
    (case-lambda
      [(locale) (locale-url locale (current-url))]
      [(locale path)
       (unless (i18n-enabled?) (error 'locale-url "no i18n section in chezstro.config.ss"))
       (href (localize-path locale path))]))

  (define (href path)
    (let ([base (config-ref 'base "/")])
      (if (and (string-prefix? "/" path) (not (string=? base "/")))
          (path-join base path)
          path)))

  ;; Absolute URL using the configured `site`, e.g. for canonical links and RSS.
  (define site-url
    (case-lambda
      [() (site-url (current-url))]
      [(path)
       (let ([site (config-ref 'site #f)])
         (if site (string-append (string-trim-trailing-slash site) (href path)) (href path)))]))

;; chezstro-ui2.10
  ;; An RSS 2.0 feed, as @astrojs/rss makes, for an endpoint (rss.xml.ss):
  ;;   (rss-feed `((title . "Blog") (description . "Notes")
  ;;               (items . ,(map (lambda (p) `((title . ,(entry-ref p 'title)) (link . ,(string-append "/blog/" (entry-slug p) "/"))
  ;;                                             (pub-date . ,(entry-ref p 'date)))) posts))))
  ;; Item keys: title, link, pub-date ("YYYY-MM-DD"), description, content
  ;; (HTML string or SXML), categories, author. Links are made absolute with `site`.
  (define (rss-feed opts)
    (define (bad fmt . args) (error 'rss-feed (apply format fmt args)))
    (unless (and (list? opts) (for-all pair? opts)) (bad "takes an alist: ((title . ...) (description . ...) (items . ...))"))
    (for-each (lambda (o) (unless (memq (car o) '(title description link language items custom-data))
                            (bad "unknown key ~a (known: title description link language items custom-data)" (car o))))
              opts)
    (unless (config-ref 'site #f) (bad "set (site . \"https://your.domain\") in the config: a feed's links are absolute"))
    (let* ([get (lambda (k d) (let ([p (assq k opts)]) (if p (cdr p) d)))]
           [title (get 'title #f)] [description (get 'description #f)]
           ;; a path from the site's root (base is added) or a full URL
           [abs (lambda (u)
                  (cond [(not (string? u)) (bad "a link is a string: ~s" u)]
                        [(let ([l (string-downcase u)]) (or (string-prefix? "http://" l) (string-prefix? "https://" l))) u]
                        [(and (string-prefix? "/" u) (not (string-prefix? "//" u))) (site-url u)]
                        [else (bad "link ~s: give a path from the site's root (/blog/a/) or a full URL" u)]))]
           [items (get 'items '())]
           [content? (exists (lambda (i) (and (list? i) (assq 'content i))) items)])
      (unless (string? title) (bad "needs a title"))
      (unless (string? description) (bad "needs a description"))
      (unless (list? items) (bad "items is a list of alists"))
      `(rss (@ (version "2.0") ,@(if content? '((xmlns:content "http://purl.org/rss/1.0/modules/content/")) '()))
         (channel
           (title ,title)
           (link ,(abs (get 'link "/")))
           (description ,description)
           ,@(let ([l (get 'language #f)]) (if l `((language ,l)) '()))
           ,@(let ([c (get 'custom-data '())])
               (if (and (list? c) (for-all pair? c)) c (bad "custom-data is a list of SXML elements: ~s" c)))
           ,@(map (lambda (i)
                    (unless (and (list? i) (for-all pair? i)) (bad "an item is an alist: ~s" i))
                    (for-each (lambda (o) (unless (memq (car o) '(title link pub-date description content categories author))
                                            (bad "unknown item key ~a (known: title link pub-date description content categories author)" (car o))))
                              i)
                    (let ([g (lambda (k) (let ([p (assq k i)]) (and p (cdr p))))])
                      (unless (or (g 'title) (g 'description)) (bad "an item needs a title or a description: ~s" i))
                      (unless (string? (g 'link)) (bad "an item needs a link: ~s" i))
                      `(item
                         ,@(if (g 'title) `((title ,(g 'title))) '())
                         (link ,(abs (g 'link)))
                         (guid (@ (isPermaLink "true")) ,(abs (g 'link)))
                         ,@(if (g 'description) `((description ,(g 'description))) '())
                         ,@(if (g 'pub-date) `((pubDate ,(rfc822-date (g 'pub-date) bad))) '())
                         ,@(map (lambda (c) `(category ,c))
                                (let ([c (or (g 'categories) '())]) (if (string? c) (list c) c)))
                         ,@(if (g 'author) `((author ,(g 'author))) '())
                         ,@(let ([c (g 'content)])
                             (cond [(not c) '()]
                                   [(string? c) `((content:encoded ,c))]
                                   [else `((content:encoded ,(sxml->html (expand-sxml c))))])))))
                  items)))))

;; chezstro-ui2.10
  ;; "YYYY-MM-DD", or with a time "THH:MM[:SS]" and Z or +HH:MM -> RFC 822 in
  ;; GMT, as RSS wants; anything else is an error, not passed through.
  (define (rfc822-date s bad)
    (define (num a b) (and (<= b (string-length s)) (string->number (substring s a b) 10)))
    (define (at i c) (and (< i (string-length s)) (char=? (string-ref s i) c)))
    (let* ([n (if (string? s) (string-length s) 0)]
           [y (and (string? s) (>= n 10) (at 4 #\-) (at 7 #\-) (num 0 4))]
           [mo (and y (num 5 7))] [d (and y (num 8 10))]
           [timed? (and y (> n 10) (memv (string-ref s 10) '(#\T #\space)))]
           [h (if timed? (and (at 13 #\:) (num 11 13)) 0)]
           [mi (if timed? (num 14 16) 0)]
           [sec-end (if (and timed? (at 16 #\:)) 19 16)]
           [sec (if (and timed? (= sec-end 19)) (num 17 19) 0)]
           ;; fractions of a second (toISOString's .000) are dropped
           [sec-end (if (and timed? (= sec-end 19) (at 19 #\.))
                        (let skip ([i 20]) (if (and (< i n) (char-numeric? (string-ref s i))) (skip (+ i 1)) (if (> i 20) i -1)))
                        sec-end)]
           [zone (cond [(not timed?) (if (= n 10) "Z" #f)]
                       [(< sec-end 0) #f]
                       [(>= n sec-end) (substring s sec-end n)]
                       [else #f])]
           [offset (cond [(member zone '("Z" "z" "")) 0]
                         [(and zone (= (string-length zone) 6) (memv (string-ref zone 0) '(#\+ #\-)) (char=? (string-ref zone 3) #\:)
                               (string->number (substring zone 1 3) 10) (string->number (substring zone 4 6) 10))
                          (* (if (char=? (string-ref zone 0) #\-) -1 1)
                             (+ (* 3600 (string->number (substring zone 1 3) 10)) (* 60 (string->number (substring zone 4 6) 10))))]
                         [else #f])])
      (unless (and y mo d h mi sec offset (<= 1 mo 12) (<= 1 d 31) (<= 0 h 23) (<= 0 mi 59) (<= 0 sec 60)
                   ;; a real day: it survives the round trip
                   (guard (e [#t #f])   ; make-date refuses Feb 30 itself
                     (let ([dt (make-date 0 sec mi h d mo y 0)])
                       (= (date-day (time-utc->date (date->time-utc dt) 0)) d))))
        (bad "pub-date ~s: give \"YYYY-MM-DD\" or \"YYYY-MM-DDTHH:MM:SS+HH:MM\"" s))
      (let* ([t (date->time-utc (make-date 0 sec mi h d mo y offset))]
             [u (time-utc->date t 0)])
        (format "~a, ~2,'0d ~a ~a ~2,'0d:~2,'0d:~2,'0d GMT"
                (vector-ref '#("Sun" "Mon" "Tue" "Wed" "Thu" "Fri" "Sat") (date-week-day u))
                (date-day u)
                (vector-ref '#("Jan" "Feb" "Mar" "Apr" "May" "Jun" "Jul" "Aug" "Sep" "Oct" "Nov" "Dec") (- (date-month u) 1))
                (date-year u) (date-hour u) (date-minute u) (date-second u)))))

  (define (string-trim-trailing-slash s)
    (if (string-suffix? "/" s) (substring s 0 (- (string-length s) 1)) s))

  (define (raw . strs) `(*raw* ,@strs))

  ;; Markdown string -> SXML fragment.
  (define (md s) (markdown->sxml s))

  ;; Markdown without the surrounding <p>, for short strings.
  (define (md-inline s)
    (let ([nodes (markdown->sxml s)])
      (if (and (= (length nodes) 1) (pair? (car nodes)) (eq? (caar nodes) 'p))
          (cdar nodes)
          nodes)))

  ;; Like Astro's class:list. Items: strings, #f, lists, or (test . "class").
  ;; Returns #f when no class applies, so the attribute is omitted.
  (define (class-list . items)
    (let ([s (string-join
      (let loop ([items items])
        (cond
          [(null? items) '()]
          [(not (car items)) (loop (cdr items))]
          [(string? (car items)) (if (string=? (car items) "") (loop (cdr items)) (cons (car items) (loop (cdr items))))]
          [(symbol? (car items)) (cons (symbol->string (car items)) (loop (cdr items)))]
          [(and (pair? (car items)) (string? (cdar items)) (not (list? (car items))))
           (if (caar items) (cons (cdar items) (loop (cdr items))) (loop (cdr items)))]
          [(list? (car items)) (append (loop (car items)) (loop (cdr items)))]
          [else (loop (cdr items))]))
      " ")])
      (if (string=? s "") #f s)))

  ;; (sort-by key list) ascending; (sort-by key list >) or a custom comparator.
  (define sort-by
    (case-lambda
      [(key lst) (sort-by key lst #f)]
      [(key lst less)
       (let ([less (or less (lambda (a b) (cond [(and (number? a) (number? b)) (< a b)]
                                                [(and (string? a) (string? b)) (string<? a b)]
                                                [else #f])))]
             [k (if (procedure? key) key (lambda (x) (if (entry? x) (entry-ref x key) (alist-ref x key))))])
         (list-sort (lambda (a b) (less (k a) (k b))) lst))]))

  (define (take lst n)
    (if (or (<= n 0) (null? lst)) '() (cons (car lst) (take (cdr lst) (- n 1)))))

  (define month-names
    '#("January" "February" "March" "April" "May" "June" "July"
       "August" "September" "October" "November" "December"))

  (define day-names '#("Sun" "Mon" "Tue" "Wed" "Thu" "Fri" "Sat"))

  ;; "2024-03-07" -> "March 7, 2024". Styles: 'long (default), 'short
  ;; ("Mar 7, 2024"), 'iso ("2024-03-07"), 'rfc822 ("Thu, 07 Mar 2024 00:00:00 GMT", for RSS).
  (define format-date
    (case-lambda
      [(s) (format-date s 'long)]
      [(s style)
       (if (not (and (string? s) (>= (string-length s) 10)))
           (format "~a" s)
           (let ([y (substring s 0 4)]
                 [m (string->number (substring s 5 7))]
                 [d (string->number (substring s 8 10))])
             (if (not (and m d (<= 1 m 12)))
                 s
                 (let ([mn (vector-ref month-names (- m 1))])
                   (case style
                     [(iso) (substring s 0 10)]
                     [(short) (format "~a ~a, ~a" (substring mn 0 3) d y)]
                     [(rfc822)
                      (guard (c [#t s]) ; impossible dates (Feb 30) stay as written
                        (let ([wd (date-week-day (make-date 0 0 0 0 d m (string->number y) 0))])
                          (format "~a, ~2,'0d ~a ~a 00:00:00 GMT" (vector-ref day-names wd) d (substring mn 0 3) y)))]
                     [else (format "~a ~a, ~a" mn d y)])))))]))
  )
