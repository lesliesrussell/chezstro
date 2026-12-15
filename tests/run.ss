;; chezstro-jvb
;; Test suite: chez --libdirs lib --script tests/run.ss [filter]
(import (chezscheme)
        (chezstro util) (chezstro html) (chezstro json) (chezstro markdown)
        (chezstro frontmatter) (chezstro router) (chezstro components)
        (chezstro context) (chezstro build) (chezstro server) (chezstro css) (chezstro images) (chezstro highlight))

(define filter-arg (let ([a (cdr (command-line))]) (and (pair? a) (car a))))
(define passed 0)
(define failed '())
(define current-group "")

(define-syntax group
  (syntax-rules ()
    [(_ name body ...)
     (when (or (not filter-arg) (string-contains name filter-arg))
       (set! current-group name)
       (let () body ... (void)))]))

(define (record! ok? name detail)
  (if ok?
      (set! passed (+ passed 1))
      (set! failed (cons (format "~a / ~a~a" current-group name detail) failed))))

(define-syntax test
  (syntax-rules ()
    [(_ name expr expected)
     (let ([e expected])
       (guard (c [#t (record! #f name (format "\n    raised: ~a" (condition->string c)))])
         (let ([v expr])
           (record! (equal? v e) name (format "\n    expected: ~s\n    got:      ~s" e v)))))]))

(define-syntax test-error
  (syntax-rules ()
    [(_ name expr substring)
     (guard (c [#t (let ([msg (condition->string c)])
                     (record! (and (string-contains msg substring) #t) name
                              (format "\n    error did not mention ~s:\n    ~a" substring msg)))])
       expr
       (record! #f name "\n    expected an error, none raised"))]))

(define (contains? s sub) (and (string-contains s sub) #t))
(define (md s) (sxml->html (markdown->sxml s)))

;; ------------------------------------------------------------ html
(group "html"
  (test "escapes text" (sxml->html '(p "a < b & \"c\"")) "<p>a &lt; b &amp; \"c\"</p>")
  (test "escapes attrs" (sxml->html '(a (@ (title "\"x\" & <y>")) "t")) "<a title=\"&quot;x&quot; &amp; &lt;y&gt;\">t</a>")
  (test "void elements" (sxml->html '(div (br) (img (@ (src "a.png"))))) "<div><br><img src=\"a.png\"></div>")
  (test "boolean attrs" (sxml->html '(input (@ (disabled #t) (hidden #f) (checked)))) "<input disabled checked>")
  (test "class lists" (sxml->html '(p (@ (class ("a" #f "b"))) "x")) "<p class=\"a b\">x</p>")
  (test "doctype on html root" (sxml->html '(html (body))) "<!DOCTYPE html><html><body></body></html>")
  (test "fragments flatten" (sxml->html '((p "a") ((p "b")) #f ())) "<p>a</p><p>b</p>")
  (test "raw passthrough" (sxml->html '(div (*raw* "<b>x</b>"))) "<div><b>x</b></div>")
  (test "script is raw text" (sxml->html '(script "a<b && c")) "<script>a<b && c</script>")
  (test "numbers" (sxml->html '(span 42)) "<span>42</span>")
  (test "xml self-closes" (sxml->xml '(feed (link (@ (href "x"))))) "<?xml version=\"1.0\" encoding=\"UTF-8\"?><feed><link href=\"x\"/></feed>"))

;; ------------------------------------------------------------ json
(group "json"
  (test "object" (json->string '((a . 1) (b . "x"))) "{\"a\":1,\"b\":\"x\"}")
  (test "array + literals" (json->string '(1 #t #f null)) "[1,true,false,null]")
  (test "escapes" (json->string "a\"b\n</script>") "\"a\\\"b\\n\\u003c/script\\u003e\"")
  (test "string-headed lists are arrays" (json->string '(("a" "b") ("c" "d"))) "[[\"a\",\"b\"],[\"c\",\"d\"]]")
  (test "non-finite -> null" (json->string (list +inf.0 +nan.0)) "[null,null]")
  (test "nested" (json->string '((xs . (1 2)) (o . ((k . "v"))))) "{\"xs\":[1,2],\"o\":{\"k\":\"v\"}}"))

;; ------------------------------------------------------------ frontmatter
(group "frontmatter"
  (let-values ([(fm body) (split-frontmatter "---\ntitle: \"Hi: there\"\nn: 3\nf: 1.5\nok: true\ntags: [a, \"b, c\"]\nlist:\n  - x\n  - y\nnested:\n  k: v\n  deep:\n    z: 1\n# comment\nempty:\n---\nBody\n")])
    (test "string" (alist-ref fm 'title) "Hi: there")
    (test "integer" (alist-ref fm 'n) 3)
    (test "decimal" (alist-ref fm 'f) 1.5)
    (test "boolean" (alist-ref fm 'ok) #t)
    (test "inline list" (alist-ref fm 'tags) '("a" "b, c"))
    (test "block list" (alist-ref fm 'list) '("x" "y"))
    (test "nested map" (alist-ref* fm 'nested 'deep 'z) 1)
    (test "empty value" (alist-ref fm 'empty) 'null)
    (test "body" body "Body\n"))
  (let-values ([(fm body) (split-frontmatter "no frontmatter\n---\n")])
    (test "absent" fm '())
    (test "absent body" body "no frontmatter\n---\n"))
  (test "quoted value with comment" (parse-scalar "\"Hello: world\" # c") "Hello: world")
  (test "single-quoted with comment" (parse-scalar "'it''s' # c") "it's")
  (test "dates stay strings" (parse-scalar "2026-01-02") "2026-01-02")
  (test "list of maps" (parse-yaml "people:\n  - name: a\n    age: 1\n  - name: b\n") '((people ((name . "a") (age . 1)) ((name . "b"))))))

;; ------------------------------------------------------------ markdown
(group "markdown"
  (test "heading ids" (md "# Hello, World!") "<h1 id=\"hello-world\">Hello, World!</h1>")
  (test "duplicate heading ids" (md "## A\n## A") "<h2 id=\"a\">A</h2><h2 id=\"a-1\">A</h2>")
  (test "emphasis" (md "*a* **b** ***c*** _d_ ~~e~~") "<p><em>a</em> <strong>b</strong> <strong><em>c</em></strong> <em>d</em> <del>e</del></p>")
  (test "intraword underscore" (md "snake_case_name") "<p>snake_case_name</p>")
  (test "code span escapes" (md "`<a>` and ``x ` y``") "<p><code>&lt;a&gt;</code> and <code>x ` y</code></p>")
  (test "link with title" (md "[t](/u \"T\")") "<p><a href=\"/u\" title=\"T\">t</a></p>")
  (test "image" (md "![alt *x*](/i.png)") "<p><img src=\"/i.png\" alt=\"alt x\"></p>")
  (test "autolink" (md "<https://a.dev>") "<p><a href=\"https://a.dev\">https://a.dev</a></p>")
  (test "backslash escape" (md "\\*not em\\*") "<p>*not em*</p>")
  (test "hard break" (md "a  \nb") "<p>a<br>b</p>")
  (test "inline html" (md "a <kbd>K</kbd> b") "<p>a <kbd>K</kbd> b</p>")
  (test "entity" (md "&copy; &amp;") "<p>&copy; &amp;</p>")
  (test "fenced code" (md "```js\nif (a<b) {}\n```")
        "<pre class=\"chz-code\" data-language=\"js\"><code class=\"language-js\"><span class=\"line\"><span class=\"k\">if</span> <span class=\"u\">(</span>a<span class=\"o\">&lt;</span>b<span class=\"u\">)</span> <span class=\"u\">{}</span></span></code></pre>")
  (test "indented code" (md "    x = 1\n") "<pre class=\"chz-code\"><code><span class=\"line\">x = 1</span></code></pre>")
  (test "tight list" (md "- a\n- b") "<ul><li>a</li><li>b</li></ul>")
  (test "loose list" (md "- a\n\n- b") "<ul><li><p>a</p></li><li><p>b</p></li></ul>")
  (test "nested list" (md "- a\n  - b\n- c") "<ul><li>a<ul><li>b</li></ul></li><li>c</li></ul>")
  (test "ordered start" (md "3. x\n4. y") "<ol start=\"3\"><li>x</li><li>y</li></ol>")
  (test "blockquote" (md "> a\n> b") "<blockquote><p>a\nb</p></blockquote>")
  (test "hr" (md "a\n\n***\n\nb") "<p>a</p><hr><p>b</p>")
  (test "html block" (md "<div class=\"x\">\n*raw*\n</div>") "<div class=\"x\">\n*raw*\n</div>\n")
  (test "table" (md "| a | b |\n|---|:-:|\n| 1 | 2 |") "<table><thead><tr><th>a</th><th style=\"text-align:center\">b</th></tr></thead><tbody><tr><td>1</td><td style=\"text-align:center\">2</td></tr></tbody></table>")
  (test "ids skip used suffixes" (md "# A\n# A\n# A-1") "<h1 id=\"a\">A</h1><h1 id=\"a-1\">A</h1><h1 id=\"a-1-1\">A-1</h1>")
  (test "inline tag starts paragraph" (md "<kbd>C</kbd> to *copy*") "<p><kbd>C</kbd> to <em>copy</em></p>")
  (test "comment block ends at -->" (md "<!-- c -->\n*para*") "<!-- c -->\n<p><em>para</em></p>")
  (test "heading list" (markdown-headings (markdown->sxml "# T\n## A *b*\ntext\n### C"))
        '(((depth . 1) (slug . "t") (text . "T")) ((depth . 2) (slug . "a-b") (text . "A b")) ((depth . 3) (slug . "c") (text . "C")))))

;; ------------------------------------------------------------ router
(group "router"
  (define (out file params) (route-output-path (file->route file) params 'directory))
  (define (url file params) (route-url (file->route file) params 'directory))
  (test "index" (out "index.ss" '()) "index.html")
  (test "page" (out "about.ss" '()) "about/index.html")
  (test "page url" (url "about.md" '()) "/about/")
  (test "nested index" (out "blog/index.ss" '()) "blog/index.html")
  (test "file format" (route-output-path (file->route "about.ss") '() 'file) "about.html")
  (test "404" (out "404.ss" '()) "404.html")
  (test "endpoint" (out "rss.xml.ss" '()) "rss.xml")
  (test "endpoint kind" (route-kind (file->route "feed.json.ss")) 'endpoint)
  (test "dynamic" (out "blog/[slug].ss" '((slug . "hi"))) "blog/hi/index.html")
  (test "partial dynamic" (out "p/post-[id].ss" '((id . 7))) "p/post-7/index.html")
  (test "rest param" (out "docs/[...path].ss" '((path . "a/b"))) "docs/a/b/index.html")
  (test "empty rest param" (out "docs/[...path].ss" '((path . ""))) "docs/index.html")
  (test "param names" (route-param-names (file->route "[lang]/[...rest].ss")) '(lang rest))
  (test "underscore ignored" (file->route "_partial.ss") #f)
  (test "underscore dir ignored" (file->route "_lib/x.ss") #f)
  (test "other files ignored" (file->route "notes.txt") #f)
  (test-error "params cannot escape" (out "blog/[slug].ss" '((slug . "../../x"))) "unsafe path")
  (test-error "missing param" (out "blog/[slug].ss" '()) "missing param slug"))

;; ------------------------------------------------------------ components
(group "components"
  (define _reset (reset-components!))
  (define-component (Box title [tone "plain"])
    `(section (@ (class ,tone)) (h2 ,title) (slot) (footer (slot (@ (name "foot")) "default foot"))))
  (define-component (Wrap)
    `(Box (@ (title "inner")) (slot)))
  (define-component (Echo) `(i ,(length children) ,(prop-ref props 'x "none")))
  (define-component (Broken) (car '()))
  (define-component (Icon) '(svg "I"))
  (define-component (Shell) `(div (header (slot (@ (name "icon")))) (main (slot))))
  (define-component (Fwd) `(Shell (slot (@ (name "icon") (slot "icon"))) (slot)))
  (define-component (nav) `(nav (@ (class "n")) (slot)))
  (define-component (Kids) `(ul ,@children))
  (define (render x) (sxml->html (expand-sxml x)))
  (test "props + default + slot" (render '(Box (@ (title "T")) (p "body")))
        "<section class=\"plain\"><h2>T</h2><p>body</p><footer>default foot</footer></section>")
  (test "named slot" (render '(Box (@ (title "T") (tone "warn")) (span (@ (slot "foot")) "F") "x"))
        "<section class=\"warn\"><h2>T</h2>x<footer><span>F</span></footer></section>")
  (test "slot forwarding" (render '(Wrap (b "deep")))
        "<section class=\"plain\"><h2>inner</h2><b>deep</b><footer>default foot</footer></section>")
  (test "component fills named slot" (render '(Shell (Icon (@ (slot "icon"))) (p "b")))
        "<div><header><svg>I</svg></header><main><p>b</p></main></div>")
  (test "named slot forwarding" (render '(Fwd (Icon (@ (slot "icon"))) (p "b")))
        "<div><header><svg>I</svg></header><main><p>b</p></main></div>")
  (test "slot attr inside a fragment child" (render `(Shell ,(list '(i (@ (slot "icon")) "H") '(b "B"))))
        "<div><header><i>H</i></header><main><b>B</b></main></div>")
  (test "children keep document order" (render '(Kids (b "1") (i (@ (slot "x")) "2") (b "3")))
        "<ul><b>1</b><i>2</i><b>3</b></ul>")
  (test "self-named component terminates" (render '(nav (a "x"))) "<nav class=\"n\"><a>x</a></nav>")
  (test "props/children bound" (render '(Echo (@ (x "y")) (a) (b))) "<i>2y</i>")
  (test "non-string props" (let ([v '(1 2 3)]) (render `(Echo (@ (x ,(length v)))))) "<i>03</i>")
  (parameterize ([page-islands (make-hashtable string-hash string=?)])
    (test "island markup" (render '(island (@ (component "Clock") (client "idle") (props ((tz . "UTC")))) (p "ssr")))
          "<chez-island component=\"Clock\" client=\"idle\" props=\"{&quot;tz&quot;:&quot;UTC&quot;}\"><p>ssr</p></chez-island>")
    (test "island SSR via component" (render '(island (@ (component "Echo") (props ((x . "p"))))))
          "<chez-island component=\"Echo\" client=\"load\" props=\"{&quot;x&quot;:&quot;p&quot;}\"><i>0p</i></chez-island>")
    (test "client:only has no SSR" (render '(island (@ (component "Echo") (client "only"))))
          "<chez-island component=\"Echo\" client=\"only\" props=\"{}\"></chez-island>")
    (test "islands tracked" (list-sort string<? (vector->list (hashtable-keys (page-islands)))) '("Clock" "Echo")))
  (test-error "bad client directive" (render '(island (@ (component "X") (client "never")))) "client must be")
  (test-error "component errors name the component" (render '(div (Broken))) "in component Broken")
  (reset-components!))

;; ------------------------------------------------------------ scoped css
;; chezstro-7ua
(group "css"
  (define (sc css) (scope-css css "x"))
  (define w ":where([data-cs-x])")
  (define-component (Styled) `(div (p "a") (Plain (b "slot")) (style "p { c: d }")))
  (define-component (Plain) `(section (slot)))
  (define-component (Glob) `(i (style (@ (global)) "body { m: 0 }")))
  (define-component (Inl) `(i (style (@ (inline)) "i { k: v }")))
  (define-component (Wrap) `(section ,@children (style "p{color:blue}")))
  (define (render x)
    (parameterize ([page-styles (make-style-collector)])
      (let ([html (sxml->html (expand-sxml x))])
        (cons html (collected-styles (page-styles))))))
  (test "compound + combinator" (sc ".a b > c { x: y }") (string-append ".a" w " b" w " > c" w " {" " x: y }"))
  (test "selector list" (sc "a, b{}") (string-append "a" w ", b" w " {}"))
  (test "pseudo-element" (sc "p::before, li:after {}") (string-append "p" w "::before, li" w ":after {}"))
  (test "pseudo-class kept before scope" (sc "a:hover:not(.x, .y) {}") (string-append "a:hover:not(.x, .y)" w " {}"))
  (test ":global" (sc ":global(body) .c, :global(.dark) {}") (string-append "body .c" w ", .dark {}"))
  (test "media recursion" (sc "@media (min-width: 1px) { a { } }") (string-append "@media (min-width: 1px) {\na" w " { }\n}"))
  (test "keyframes untouched" (sc "@keyframes k { from { o: 0 } }") "@keyframes k { from { o: 0 } }")
  (test "statement at-rule" (sc "@import url(a.css);") "@import url(a.css);")
  (test "comments and strings" (sc "/* a { */ a { content: \"}\" }") (string-append "a" w " { content: \"}\" }"))
  (test "scope ids are stable and lowercase" (scope-id 'Card) (string-downcase (scope-id "Card")))
  (let* ([id (symbol->string (scope-attr-name (scope-id 'Styled)))]
         [r (render '(Styled))])
    (test "template tagged, nested output not"
          (car r) (format "<div ~a><p ~a>a</p><section><b ~a>slot</b></section></div>" id id id))
    (test "style hoisted and scoped" (cdr r) (list (format "p:where([~a]) { c: d }" id))))
  (test "dedup across instances" (length (cdr (render '((Styled) (Styled))))) 1)
  (test "global style unscoped, nothing tagged" (render '(Glob)) '("<i></i>" "body { m: 0 }"))
  (test "inline style left in place" (render '(Inl)) '("<i><style>i { k: v }</style></i>"))
  (test "children not scoped or extracted"
        (car (render '(Wrap (p "from page") (style "body{margin:0}"))))
        (let ([id (symbol->string (scope-attr-name (scope-id 'Wrap)))])
          (format "<section ~a><p>from page</p><style>body{margin:0}</style></section>" id)))
  (test "at-rule without space" (sc "@media(max-width:1px){a{}}") (string-append "@media(max-width:1px) {\na" w " {}\n}"))
  (test "@starting-style scoped" (sc "@starting-style { a { o: 0 } }") (string-append "@starting-style {\na" w " { o: 0 }\n}"))
  (test "comment markers in strings kept" (sc "a { content: \"/* x */\" }") (string-append "a" w " { content: \"/* x */\" }"))
  (test ":global inside compound" (sc "h2:global(.x) b {}") (string-append "h2.x b" w " {}")))

;; ------------------------------------------------------------ images
;; chezstro-7n4
(group "images"
  (define (bv . xs) (u8-list->bytevector xs))
  (define (pad b n) (let ([out (make-bytevector n 0)]) (bytevector-copy! b 0 out 0 (bytevector-length b)) out))
  (test "png" (image-dimensions (pad (bv #x89 80 78 71 13 10 26 10 0 0 0 13 73 72 68 82 0 0 6 64 0 0 3 132) 32)) '(1600 900 "png"))
  (test "gif" (image-dimensions (pad (bv 71 73 70 56 57 97 44 1 200 0) 16)) '(300 200 "gif"))
  (test "jpeg SOF0" (image-dimensions (pad (bv #xFF #xD8 #xFF #xE0 0 4 0 0 #xFF #xC0 0 17 8 1 44 2 88 3) 40)) '(600 300 "jpeg"))
  (test "webp VP8X" (image-dimensions (pad (bv 82 73 70 70 0 0 0 0 87 69 66 80 86 80 56 88 10 0 0 0 0 0 0 0 #x1F 3 0 #xC7 1 0) 40)) '(800 456 "webp"))
  (test "svg attrs" (image-dimensions (string->utf8 "<svg xmlns=\"x\" width=\"120px\" height=\"40\"></svg>")) '(120 40 "svg"))
  (test "svg viewBox" (image-dimensions (string->utf8 "<?xml?><svg viewBox=\"0 0 32 16\"/>")) '(32 16 "svg"))
  (test "garbage" (image-dimensions (bv 1 2 3)) #f)
  (test "svg newline + single quotes" (image-dimensions (string->utf8 "<svg\nwidth='10'\n  height = \"20\">")) '(10 20 "svg"))
  (test "svg viewBox on new line" (image-dimensions (string->utf8 "<svg\nviewBox=\"0,0 5 7\">")) '(5 7 "svg"))
  (test "exif rotation swaps dims"
        (image-dimensions (pad (bv #xFF #xD8 #xFF #xE1 0 34 69 120 105 102 0 0 73 73 42 0 8 0 0 0 1 0
                                   #x12 1 3 0 1 0 0 0 6 0 0 0 0 0 0 0
                                   #xFF #xC0 0 17 8 3 132 6 64 3) 80))
        '(900 1600 "jpeg"))
  (test "zero size rejected" (image-dimensions (string->utf8 "<svg viewBox=\"0 0 0 0\">")) #f)
  (test "real jpeg asset" (image-dimensions (read-file-bytes "examples/blog/src/assets/dusk.jpg")) '(1600 900 "jpeg")))

;; ------------------------------------------------------------ highlighting
;; chezstro-9yf
(group "highlight"
  (define (classes code lang) (filter car (highlight-code code lang)))
  (test "scheme" (classes "(define (f x) \"s\" #t 1) ; c" "scheme")
        '((u . "(") (k . "define") (u . "(") (f . "f") (u . ")") (s . "\"s\"") (l . "#t") (n . "1") (u . ")") (c . "; c")))
  (test "js call + template string" (classes "fetch(`/a/${b}`) // x" "js")
        '((f . "fetch") (u . "(") (s . "`/a/${b}`") (u . ")") (c . "// x")))
  (test "json keys vs values" (classes "{\"a\": \"b\"}" "json") '((u . "{") (p . "\"a\"") (u . ":") (s . "\"b\"") (u . "}")))
  (test "css decl vs selector" (classes "a:hover { color: #fff }" "css")
        '((g . "a") (k . ":hover") (u . "{") (p . "color") (u . ":") (n . "#fff") (u . "}")))
  (test "css media prelude" (classes "@media (min-width: 2px) {}" "css")
        '((k . "@media") (u . "(") (p . "min-width") (u . ":") (n . "2px") (u . ")") (u . "{}")))
  (test "html" (classes "<a href='x'>&amp;</a>" "html")
        '((u . "<") (g . "a") (a . "href") (o . "=") (s . "'x'") (u . ">") (l . "&amp;") (u . "</") (g . "a") (u . ">")))
  (test "shell" (classes "ls -la $HOME # c" "sh") '((f . "ls") (a . "-la") (v . "$HOME") (c . "# c")))
  (test "python docstring" (classes "def f():\n  \"\"\"d\"\"\"" "py") '((k . "def") (f . "f") (u . "()") (o . ":") (s . "\"\"\"d\"\"\"")))
  (test "diff" (classes "+a\n-b\n c" "diff") '((i . "+a") (d . "-b")))
  (test "unknown language is plain" (highlight-code "x <y>" "cobol") '((#f . "x <y>")))
  (test "unterminated string does not fail" (classes "\"abc" "js") '((s . "\"abc")))
  (test "multi-line comment split per line"
        (sxml->html (code-block "/* a\nb */" "js"))
        "<pre class=\"chz-code\" data-language=\"js\"><code class=\"language-js\"><span class=\"line\"><span class=\"c\">/* a</span></span>\n<span class=\"line\"><span class=\"c\">b */</span></span></code></pre>")
  (let-values ([(lang marks title) (parse-fence-info "ts {1,3-4} title=\"src/a.ts\"")])
    (test "fence info" (list lang marks title) '("ts" (1 3 4) "src/a.ts")))
  (let-values ([(lang marks title) (parse-fence-info "{2}")])
    (test "fence info without lang" (list lang marks title) '(#f (2) #f)))
  (test "marked lines + title" (sxml->html (code-block "a\nb" "txt {2} title=x.txt"))
        "<figure class=\"chz-code-figure\"><figcaption>x.txt</figcaption><pre class=\"chz-code\" data-language=\"txt\"><code class=\"language-txt\"><span class=\"line\">a</span>\n<span class=\"line hl\">b</span></code></pre></figure>")
  (test "disabled" (parameterize ([highlighting? #f]) (sxml->html (code-block "if" "js")))
        "<pre class=\"chz-code\" data-language=\"js\"><code class=\"language-js\"><span class=\"line\">if</span></code></pre>")
  (test "themes" (map (lambda (t) (and (theme-css t) #t)) '("ember" "paper" "auto" "none")) '(#t #t #t #f)))

;; ------------------------------------------------------------ server helpers
(group "server"
  (test "decode" (decode-url-path "/a%20b/caf%C3%A9?q=1#h") "/a b/café")
  (test "mime" (mime-type "x/y.CSS") "text/css; charset=utf-8")
  (test "mime fallback" (mime-type "x.bin") "application/octet-stream")
  (test "NUL rejected" (resolve-request-path "examples/blog/dist" (decode-url-path "/a%00%0d%0aSet-Cookie:x") "/") '(not-found . #f))
  (test "base prefix is a whole segment" (resolve-request-path "examples/blog/dist" "/docsfoo/" "/docs") '(not-found . #f))
  (test "traversal" (resolve-request-path "examples/blog/dist" "/../../etc/passwd" "/") '(not-found . #f)))

;; ------------------------------------------------------------ builds
(define tmp (path-join "tests" ".tmp"))

(define (make-project name files)
  (let ([root (path-join tmp name)])
    (remove-tree root)
    (for-each (lambda (f) (write-file-string (path-join root (car f)) (cdr f))) files)
    root))

(group "build"
  (let* ([r (build-site "examples/blog")]
         [out (build-result-out-dir r)]
         [page (lambda (rel) (read-file-string (path-join out rel)))])
    (test "page count" (length (build-result-pages r)) 11)
    (test "home has island runtime" (contains? (page "index.html") "/_chezstro/islands.js") #t)
    (test "post has no JS" (contains? (page "blog/hello-world/index.html") "<script") #f)
    (test "drafts excluded" (file-exists? (path-join out "blog/unfinished/index.html")) #f)
    (test "markdown page uses layout" (contains? (page "about/index.html") "<title>About · Chezstro</title>") #t)
    (test "toc from headings" (contains? (page "about/index.html") "href=\"#components\"") #t)
    (test "rss endpoint" (string-prefix? "<?xml" (page "rss.xml")) #t)
    (test "sitemap" (contains? (page "sitemap.xml") "<loc>https://example.com/blog/islands/</loc>") #t)
    (test "public copied" (file-exists? (path-join out "styles.css")) #t)
    (test "island js copied" (file-exists? (path-join out "_islands/Counter.js")) #t)
    (test "code theme on pages with code" (contains? (page "blog/hello-world/index.html") ".chz-code{background") #t)
    (test "no code theme without code" (contains? (page "blog/index.html") "chz-code") #f)
    (test "component css hoisted" (and (contains? (page "index.html") "<style>") (contains? (page "index.html") ":where([data-cs-")) #t)
    (test "unused component css absent" (contains? (page "404.html") "post-card") #f)
    (test "active nav" (contains? (page "blog/index.html") "<a href=\"/blog/\" class=\"active\" data-cs-") #t))

  (let ([root (make-project "minimal"
                '(("src/pages/index.ss" . "(define who \"world\")\n`(html (body (h1 \"Hello \" ,who) (p ,url)))")
                  ("src/pages/data.json.ss" . "(json->string '((ok . #t)))")
                  ("src/pages/plain.md" . "# Plain\n")
                  ("src/pages/static.html" . "<html><head></head><body>static</body></html>")))])
    (let ([r (build-site root)])
      (test "minimal index" (read-file-string (path-join root "dist/index.html"))
            "<!DOCTYPE html><html><body><h1>Hello world</h1><p>/</p></body></html>")
      (test "string endpoint" (read-file-string (path-join root "dist/data.json")) "{\"ok\":true}")
      (test "md without layout" (contains? (read-file-string (path-join root "dist/plain/index.html")) "<h1 id=\"plain\">Plain</h1>") #t)
      (test "html page copied" (contains? (read-file-string (path-join root "dist/static/index.html")) "static") #t)
      (test "no sitemap without site" (file-exists? (path-join root "dist/sitemap.xml")) #f)))

  (let ([root (make-project "base-path"
                '(("chezstro.config.ss" . "((base . \"/docs\") (format . file) (site . \"https://x.dev\"))")
                  ("src/pages/index.ss" . "`(a (@ (href ,(href \"/guide\"))) ,(site-url \"/guide\"))")
                  ("src/pages/guide.ss" . "\"guide\"")))])
    (build-site root)
    (test "base + site helpers" (read-file-string (path-join root "dist/index.html"))
          "<a href=\"/docs/guide\">https://x.dev/docs/guide</a>")
    (test "file format output" (file-exists? (path-join root "dist/guide.html")) #t)
    (test "base-aware resolve" (resolve-request-path (path-join root "dist") "/docs/guide" "/docs")
          (cons 'file (path-join root "dist/guide.html"))))

  (test-error "schema: missing field"
    (build-site (make-project "schema"
                  '(("src/content/config.ss" . "(define-collection posts (title string) (n integer 0))")
                    ("src/content/posts/a.md" . "---\nn: 2\n---\nx")
                    ("src/pages/index.ss" . "(length (get-collection \"posts\"))"))))
    "missing required field `title`")
  (test-error "schema: wrong type"
    (build-site (make-project "schema2"
                  '(("src/content/config.ss" . "(define-collection posts (title string) (n integer 0))")
                    ("src/content/posts/a.md" . "---\ntitle: t\nn: nope\n---\nx")
                    ("src/pages/index.ss" . "(length (get-collection \"posts\"))"))))
    "field `n` should be integer")
  (let ([root (make-project "schema-ok"
                '(("src/content/config.ss" . "(define-collection posts (title string) (n integer 0))")
                  ("src/content/posts/a.md" . "---\ntitle: t\n---\nx")
                  ("src/content/posts/b.ss" . "((title . \"data entry\") (n . 5))")
                  ("src/pages/index.ss" . "(format \"~a\" (map (lambda (e) (list (entry-id e) (entry-ref e 'n))) (get-collection \"posts\")))")))])
    (build-site root)
    (test "schema defaults + data entries" (read-file-string (path-join root "dist/index.html")) "((a 0) (b 5))"))
  (test-error "schema: impossible date"
    (build-site (make-project "baddate"
                  '(("src/content/config.ss" . "(define-collection posts (date date))")
                    ("src/content/posts/a.md" . "---\ndate: 2024-02-30\n---\n")
                    ("src/pages/index.ss" . "(length (get-collection \"posts\"))"))))
    "field `date` should be date")
  (let ([root (make-project "scoped"
                '(("src/layouts/Shell.ss" . "(define-component (Shell) '(b \"layout\"))")
                  ("src/pages/a.ss" . "(define-component (Shell) '(i \"local\"))\n'(Shell)")
                  ("src/pages/b.ss" . "'(Shell)")
                  ("src/pages/c.ss" . "'(html (body (island (@ (component \"W\")))))")
                  ("src/islands/W.js" . "export default () => {}")))])
    (build-site root)
    (test "page components are local" (read-file-string (path-join root "dist/b/index.html")) "<b>layout</b>")
    (test "page component used locally" (read-file-string (path-join root "dist/a/index.html")) "<i>local</i>")
    (test "doctype stays first without head"
          (string-prefix? "<!DOCTYPE html><script" (read-file-string (path-join root "dist/c/index.html"))) #t))
  (for-each
    (lambda (dir)
      (test-error (format "out-dir ~s refused" dir)
        (build-site (make-project "unsafe2" `(("chezstro.config.ss" . ,(format "((out-dir . ~s))" dir)) ("src/pages/index.ss" . "\"x\""))))
        "refusing to use out-dir"))
    '("src/" "src/pages" "public/x" "./" "/tmp/x" ".git" "Src" "SRC/pages" "chezstro.config.ss"))
  (let ([root (make-project "foreign-out"
                '(("docs/keep.txt" . "mine") ("chezstro.config.ss" . "((out-dir . \"docs\"))") ("src/pages/index.ss" . "\"x\"")))])
    (test-error "non-chezstro out-dir refused" (build-site root) "was not created by chezstro")
    (test "foreign files kept" (file-exists? (path-join root "docs/keep.txt")) #t))
  (let ([root (make-project "rebuild" '(("src/pages/index.ss" . "\"x\"")))])
    (build-site root)
    (test "rebuild over own output" (begin (build-site root) (file-exists? (path-join root "dist/index.html"))) #t))
  (test "sources survive refused out-dir" (file-exists? (path-join tmp "unsafe2/src/pages/index.ss")) #t)
  ;; chezstro-7n4: image components (output holds with or without image tools)
  (let* ([root (make-project "img"
                 '(("src/pages/index.ss" . "`(div (Image (@ (src \"dusk.jpg\") (alt \"d\") (width 400) (class \"c\")))
                                                     (Image (@ (src \"/logo.svg\") (alt \"\")))
                                                     (Image (@ (src \"https://x.dev/a.png\") (alt \"r\") (width 10)))
                                                     (Picture (@ (src \"dusk.jpg\") (alt \"p\") (widths (200 400 9999))))
                                                     (p ,(format \"~a\" (image-size \"dusk.jpg\"))))")
                   ("public/logo.svg" . "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"64\" height=\"32\"></svg>")))])
         (copy-file "examples/blog/src/assets/dusk.jpg" (path-join root "src/assets/dusk.jpg"))
         (build-site root)
         (let ([html (read-file-string (path-join root "dist/index.html"))])
           (test "Image sized" (contains? html "width=\"400\" height=\"225\" loading=\"lazy\" decoding=\"async\" class=\"c\"") #t)
           (test "Image asset emitted"
                 (let ([m (string-contains html "src=\"/_assets/")])
                   (and m (let* ([s (+ m 5)] [e (string-index-from html #\" s)])
                            (file-exists? (path-join root "dist" (substring html s e))))))
                 #t)
           (test "public image gets dimensions" (contains? html "<img src=\"/logo.svg\" alt=\"\" width=\"64\" height=\"32\"") #t)
           (test "remote passes through" (contains? html "<img src=\"https://x.dev/a.png\" alt=\"r\" width=\"10\" loading") #t)
           (test "Picture has fallback img" (contains? html "<picture>") #t)
           (test "widths above intrinsic dropped" (contains? html "9999") #f)
           (test "image-size" (contains? html "<p>(1600 . 900)</p>") #t)))
  (let ([root (make-project "img2"
                '(("src/pages/index.ss" . "`(div (Image (@ (src \"my photo's #1.jpg\") (alt \"\") (height 90))))")
                  ("src/pages/frag.html.ss" . "(define-component (Card) '(b \"c\" (style \"b{x:y}\")))\n'(Card)")))])
    (copy-file "examples/blog/src/assets/dusk.jpg" (path-join root "src/assets/my photo's #1.jpg"))
    (build-site root)
    (let ([html (read-file-string (path-join root "dist/index.html"))])
      (test "height prop sizes image" (contains? html "width=\"160\" height=\"90\"") #t)
      (test "asset names are URL-safe" (contains? html "/_assets/my-photo-s--1.") #t))
    (test "html endpoint gets styles" (contains? (read-file-string (path-join root "dist/frag.html")) "<style>b:where(") #t)
    ;; a corrupt cache entry is ignored and rebuilt
    (let ([cache (path-join root ".chezstro-cache" "images")])
      (when (file-directory? cache)
        (for-each (lambda (f) (write-file-string (path-join cache f) "RIFF")) (directory-list cache))
        (build-site root)
        (test "corrupt cache entries are replaced"
              (for-all (lambda (f) (> (bytevector-length (read-file-bytes (path-join cache f))) 4)) (directory-list cache))
              #t))))
  (test-error "unknown format rejected"
    (build-site (let ([r (make-project "fmt" '(("src/pages/index.ss" . "'(Image (@ (src \"d.jpg\") (alt \"\") (format \"../../x\")))")))])
                  (copy-file "examples/blog/src/assets/dusk.jpg" (path-join r "src/assets/d.jpg")) r))
    "unknown image format")
  (test "style close escaped in any case"
        (let ([r (make-project "styleclose" '(("src/pages/index.ss" . "(define-component (S) '(i (style \"a{content:'</StYle>'}\")))\n'(html (head) (body (S)))")))])
          (build-site r)
          (contains? (read-file-string (path-join r "dist/index.html")) "</StYle>"))
        #f)
  (let ([root (make-project "codecomp"
                '(("chezstro.config.ss" . "((code-theme . \"none\"))")
                  ("src/pages/index.ss" . "'(html (head) (body (Code (@ (lang \"js\") (code \"let x\")))))")))])
    (build-site root)
    (let ([html (read-file-string (path-join root "dist/index.html"))])
      (test "Code component" (contains? html "<span class=\"k\">let</span>") #t)
      (test "theme none emits no css" (contains? html "<style>") #f)))
  (test-error "Image requires alt"
    (build-site (make-project "noalt" '(("src/pages/index.ss" . "'(Image (@ (src \"x.png\")))"))))
    "needs an alt")
  (test-error "missing image"
    (build-site (make-project "noimg" '(("src/pages/index.ss" . "'(Image (@ (src \"nope.png\") (alt \"\")))"))))
    "image not found: src/assets/nope.png")
  (test-error "image path traversal"
    (build-site (make-project "imgdots" '(("src/pages/index.ss" . "'(Image (@ (src \"../pages/index.ss\") (alt \"\")))"))))
    "may not contain ..")
  (test-error "route collision"
    (build-site (make-project "collide"
                  '(("src/pages/a.ss" . "\"1\"") ("src/pages/a/index.ss" . "\"2\""))))
    "already produced by")
  (test-error "missing island js"
    (build-site (make-project "no-island"
                  '(("src/pages/index.ss" . "'(island (@ (component \"Nope\")))"))))
    "src/islands/Nope.js does not exist")
  (test-error "dynamic route without paths"
    (build-site (make-project "nopaths" '(("src/pages/[x].ss" . "\"x\""))))
    "get-static-paths")
  (test-error "errors name the file"
    (build-site (make-project "boom" '(("src/pages/index.ss" . "(car '())"))))
    "src/pages/index.ss")
  (test-error "unsafe out-dir"
    (build-site (make-project "unsafe" '(("chezstro.config.ss" . "((out-dir . \"..\"))") ("src/pages/index.ss" . "\"x\""))))
    "refusing to use out-dir")
  (remove-tree tmp))

;; ------------------------------------------------------------ report
(for-each (lambda (f) (printf "FAIL ~a\n" f)) (reverse failed))
(printf "\n~a passed, ~a failed\n" passed (length failed))
(exit (if (null? failed) 0 1))
