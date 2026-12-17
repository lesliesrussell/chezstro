;; chezstro-jvb
;; Test suite: chez --libdirs lib --script tests/run.ss [filter]
(import (chezscheme)
        (chezstro util) (chezstro html) (chezstro json) (chezstro markdown)
        (chezstro frontmatter) (chezstro router) (chezstro components)
        (chezstro context) (chezstro build) (chezstro check) (chezstro server) (chezstro css) (chezstro images) (chezstro highlight) (chezstro redirects)
        (chezstro integrations) (chezstro request)
        (chezstro scaffold) (chezstro deploy)
        (chezstro actions)  ; chezstro-pfu.2  ; chezstro-r4d.2, chezstro-r4d.5
        (chezstro gzip)  ; chezstro-pfu.7.3
        (chezstro env)  ; chezstro-pfu.5
        (only (chezstro container) open-container render-component render-page render-page-html container-request)   ; chezstro-ui2.12
        (only (chezstro content) fetch-text)  ; chezstro-pfu.6
        (chezstro sodium) (chezstro server-islands)  ; chezstro-pfu.4
        (only (chezstro runtime) livereload-js framework-adapters prefetch-js islands-runtime-js dev-toolbar-js)  ; chezstro-2tg.2, chezstro-2tg.1, chezstro-hm4
        (only (chezstro fonts) parse-google-css)  ; chezstro-2tg.5
        (only (chezstro island-modules) ssr-styles)  ; chezstro-l56
        (only (chezstro island-ssr) island-ssr-script)  ; chezstro-qww
        (chezstro scheme-islands)  ; chezstro-88b.1
        (only (chezstro assets) script-sources script-needs-node? needs-node? stylesheet-sources stylesheet-manifest-file tailwind-import? tailwind-v4-import?))  ; chezstro-ui2.1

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
  (test "table" (md "| a | b |\n|---|:-:|\n| 1 | 2 |") "<table><thead><tr><th>a</th><th align=\"center\">b</th></tr></thead><tbody><tr><td>1</td><td align=\"center\">2</td></tr></tbody></table>")
  (test "ids skip used suffixes" (md "# A\n# A\n# A-1") "<h1 id=\"a\">A</h1><h1 id=\"a-1\">A</h1><h1 id=\"a-1-1\">A-1</h1>")
  (test "inline tag starts paragraph" (md "<kbd>C</kbd> to *copy*") "<p><kbd>C</kbd> to <em>copy</em></p>")
  (test "comment block ends at -->" (md "<!-- c -->\n*para*") "<!-- c -->\n<p><em>para</em></p>")
  ;; chezstro-xm6
  (test "prose with ]: is not a definition" (md "[Update]: the API changed, see below.") "<p>[Update]: the API changed, see below.</p>")
  (test "definition cannot interrupt a paragraph" (md "text\n[foo]: /x") "<p>text\n[foo]: /x</p>")
  (test "footnote-style line kept" (md "[^1]: The note.") "<p>[^1]: The note.</p>")
  (test "definition after heading" (md "# H\n[a]: /x\n\n[a]") "<h1 id=\"h\">H</h1><p><a href=\"/x\">a</a></p>")
  (parameterize ([mdx-enabled? #t])
    (test "::: inside a fence does not close a container"
          (md ":::(aside)\n```md\n:::tip\nHi\n:::\n```\nafter\n:::\n\nout")
          (string-append "<aside>" (sxml->html (code-block ":::tip\nHi\n:::\n" "md")) "<p>after</p></aside><p>out</p>")))
  (test "yaml # inside quotes" (assoc "\"a # b\"" (map (lambda (p) (cons (cdr p) (car p))) (highlight-code "k: \"a # b\"" "yaml")))
        '("\"a # b\"" . s))
  ;; chezstro-cda
  (test "full reference link" (md "see [docs][d]\n\n[d]: /docs \"The docs\"") "<p>see <a href=\"/docs\" title=\"The docs\">docs</a></p>")
  (test "collapsed + shortcut, case-insensitive" (md "[Foo][] and [foo]\n\n[FOO]: /f") "<p><a href=\"/f\">Foo</a> and <a href=\"/f\">foo</a></p>")
  (test "reference image" (md "![alt][i]\n\n[i]: /a.png") "<p><img src=\"/a.png\" alt=\"alt\"></p>")
  (test "definition before use, angle dest" (md "[x]: <a b.html>\n\n[x]") "<p><a href=\"a b.html\">x</a></p>")
  (test "first definition wins" (md "[a]\n\n[a]: /1\n[a]: /2") "<p><a href=\"/1\">a</a></p>")
  (test "undefined ref stays text" (md "[nope] and [x][nope]") "<p>[nope] and [x][nope]</p>")
  (test "definition in code fence kept" (contains? (md "```\n[a]: /x\n```\n\n[a]") "[a]: /x</span></code></pre><p>[a]</p>") #t)
  (test "setext h1" (md "Title\n=====") "<h1 id=\"title\">Title</h1>")
  (test "setext h2 multi-line" (md "Sub *t*\nmore\n---\n\npara") "<h2 id=\"sub-t-more\">Sub <em>t</em>\nmore</h2><p>para</p>")
  (test "lone --- still a rule" (md "a\n\n---") "<p>a</p><hr>")
  (test "setext in headings list" (map (lambda (h) (alist-ref h 'depth)) (markdown-headings (markdown->sxml "A\n=\n\nB\n-"))) '(1 2))
  ;; chezstro-kzs
  (test "braces are text in plain markdown" (md "a {(b)} c") "<p>a {(b)} c</p>")
  (parameterize ([mdx-enabled? #t]
                 [markdown-evaluator (lambda (e fm) (eval `(let ([frontmatter ',fm]) ,e) (environment '(chezscheme))))]
                 [markdown-frontmatter '((n . 3))])
    (test "inline literal" (md "x {(b \"y\")} z") "<p>x <b>y</b> z</p>")
    (test "inline expression" (md "n={,(* 2 (cdr (assq 'n frontmatter)))}!") "<p>n=6!</p>")
    (test "block expression" (md "{(div (@ (class \"k\")) \"hi\")}") "<div class=\"k\">hi</div>")
    (test "multi-line block expression" (md "{(ul\n  (li \"a\"))}") "<ul><li>a</li></ul>")
    (test "expression at line start continues paragraph" (md "a\n{,(+ 1 1)} b") "<p>a\n2 b</p>")
    (test "container" (md ":::(section (@ (id \"s\")))\n**bold**\n:::") "<section id=\"s\"><p><strong>bold</strong></p></section>")
    (test "nested containers" (md ":::(div)\n:::(span)\nx\n:::\n:::") "<div><span><p>x</p></span></div>")
    (test "escaped brace stays text" (md "\\{(b)}") "<p>{(b)}</p>")
    (test "braces in code untouched" (md "`{(b)}`") "<p><code>{(b)}</code></p>")
    (test "unbalanced brace is text" (md "a {(b c") "<p>a {(b c</p>")
    (test "probe does not evaluate" (let ([n 0]) (parameterize ([markdown-evaluator (lambda (e fm) (set! n (+ n 1)) "v")])
                                                   (md "p\n{,(x)}") n)) 1))
  (test-error "unclosed container" (parameterize ([mdx-enabled? #t]) (md ":::(div)\nx")) "never closed")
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
  (test "transition-name to style" (render '(h1 (@ (transition-name "hero") (style "color:red")) "x"))
        "<h1 style=\"color:red; view-transition-name: hero\">x</h1>")
  (test "transition-persist uses id" (render '(div (@ (id "player") (transition-persist)) "x"))
        "<div id=\"player\" data-chz-persist=\"player\">x</div>")
  (test "transition-persist with value" (render '(div (@ (transition-persist "p")))) "<div data-chz-persist=\"p\"></div>")
  (test-error "bad transition-name" (render '(h1 (@ (transition-name "a b")))) "letters, digits")
  (test "island keeps transition-persist" (contains? (render '(island (@ (component "C") (client "only") (transition-persist "ctr")))) "data-chz-persist=\"ctr\"") #t)  ; chezstro-xm6
  ;; chezstro-apz
  (test "framework island" (render '(island (@ (component "Chart") (framework "react") (client "only"))))
        "<chez-island component=\"Chart\" client=\"only\" framework=\"react\" props=\"{}\"></chez-island>")
  (test-error "unknown framework" (render '(island (@ (component "C") (framework "angular")))) "framework must be")
  (test-error "persist needs a key" (render '(div (@ (transition-persist)))) "needs a value")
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
  ;; chezstro-33w
  (let-values ([(lang marks title) (parse-fence-info "title=\"app.js\"")])
    (test "title-only fence" (list lang title) '(#f "app.js")))
  (test "yaml keeps trailing space and CR" (apply string-append (map cdr (highlight-code "a: v   \n- \r\nb: 1 # c" "yaml")))
        "a: v   \n- \r\nb: 1 # c")
  (let ([chars (string->list "abcxyz019 \t\n\r\"'`#;/\\*{}[]()<>=:-+.,$@!&|%~_^?")]
        [langs '("scheme" "js" "ts" "json" "css" "html" "sh" "py" "rust" "go" "c" "java" "yaml" "diff")])
    (random-seed 7)
    (test "token round-trip fuzz (all languages)"
          (let loop ([k 0] [bad '()])
            (if (= k 300)
                bad
                (let* ([len (random 60)]
                       [s (list->string (map (lambda (_) (list-ref chars (random (length chars)))) (iota len)))]
                       [lang (list-ref langs (mod k (length langs)))])
                  (loop (+ k 1)
                        (if (string=? s (apply string-append (map cdr (highlight-code s lang)))) bad (cons (cons lang s) bad))))))
          '()))
  (test "themes" (map (lambda (t) (and (theme-css t) #t)) '("ember" "paper" "auto" "none")) '(#t #t #t #f)))

;; ------------------------------------------------------------ server helpers
(group "server"
  (test "decode" (decode-url-path "/a%20b/caf%C3%A9?q=1#h") "/a b/café")
  ;; chezstro-n6c
  (test "request threads get their own random seeds"
        (let ([seeds (map (lambda (i) (fresh-random-seed)) (iota 8))])
          (list (for-all (lambda (s) (<= 1 s 4294967295)) seeds)
                (> (length (fold-left (lambda (acc s) (if (memv s acc) acc (cons s acc))) '() seeds)) 1)))
        '(#t #t))
  ;; chezstro-u94
  (test "control bytes in a request target"
        (map bad-request-target? (list "/x?a=1&b=%0d" "/x?a\rSet-Cookie:\tp=1" "/x?a\x1b;]0" "/x\x7f;" "/caf\xe9;?q=\xe9;" ""))
        '(#f #t #t #t #f #t))
  (test "request methods are tokens"
        (map method-token? (list "GET" "M-SEARCH" "PO\rST" "G\x1b;ET" "GET\t/x" "" "G\xe9;T"))
        '(#t #t #f #f #f #f #f))
;; chezstro-a7o
  (test "an on-demand page's canonical URL stays on the site"
        (list (canonical-page-path "/" "//evil.com") (canonical-page-path "/b/" "//evil.com")
              (canonical-page-path "/b" "/a//b") (canonical-page-path "/" "/x") (canonical-page-path "/" "//"))
        '("/evil.com/" "/b/evil.com/" "/b/a/b/" "/x/" "/"))
;; chezstro-b7m
  (test "a decoded path's % is encoded again, not taken for an escape"
        (map encode-decoded-path '("/%41/" "/a b/" "/%2F/" "/é/"))
        '("/%2541/" "/a%20b/" "/%252F/" "/%C3%A9/"))
  (let ([out "tests/.tmp/b7m-dist"])
    (write-file-string (path-join out "%41" "index.html") "x")
    (test "a directory's redirect keeps its % (the page /%2541 is the folder %41)"
          (resolve-request-path out (decode-url-path "/%2541") "/")
          '(redirect . "/%2541/")))
  (test "mime" (mime-type "x/y.CSS") "text/css; charset=utf-8")
  (test "mime fallback" (mime-type "x.bin") "application/octet-stream")
  (test "NUL rejected" (resolve-request-path "examples/blog/dist" (decode-url-path "/a%00%0d%0aSet-Cookie:x") "/") '(not-found . #f))
  (test "base prefix is a whole segment" (resolve-request-path "examples/blog/dist" "/docsfoo/" "/docs") '(not-found . #f))
  ;; chezstro-9ms
  (test "match pattern" (match-pattern "/blog/[slug]/" "/blog/hi") '(("slug" . "hi")))
  (test "rest pattern" (match-pattern "/docs/[...p]" "/docs/a/b") '(("p" . "a/b")))
  (test "no match" (match-pattern "/blog/[slug]" "/blog/a/b") #f)
  (test "fill keeps trailing slash" (fill-pattern "/posts/[slug]/" '(("slug" . "x"))) "/posts/x/")
  (let ([rs (parse-redirects '(("/old" . "/new") ("/b/[s]" . ((destination . "/p/[s]") (status . 308)))))])
    (test "find static (trailing slash ignored)" (call-with-values (lambda () (find-redirect rs "/old/")) list) '("/new" 301))
    (test "find dynamic" (call-with-values (lambda () (find-redirect rs "/b/x")) list) '("/p/x" 308))
    ;; chezstro-kjq: the browser would resolve these outside the destination
    (test "a captured . or .. doesn't match"
          (map (lambda (p) (call-with-values (lambda () (find-redirect rs p)) list)) '("/b/.." "/b/." "/b/%2e%2E" "/b/..x"))
          '((#f #f) (#f #f) (#f #f) ("/p/..x" 308)))
    (test "nor anywhere in a rest param"
          (list (match-pattern "/d/[...p]" "/d/a/../../x") (match-pattern "/d/[...p]" "/d/a/%2E/x") (match-pattern "/d/[...p]" "/d/a/b"))
          '(#f #f (("p" . "a/b"))))
    ;; chezstro-zeh: paths are matched decoded, so a captured % is text
    (test "a captured % stays a %"
          (map (lambda (p) (call-with-values (lambda () (find-redirect rs p)) list)) (list (decode-url-path "/b/%2541") "/b/a b"))
          '(("/p/%2541" 308) ("/p/a%20b" 308)))
    (test "find none" (call-with-values (lambda () (find-redirect rs "/zzz")) list) '(#f #f)))
  (test "encoded captures" (fill-pattern "/[...p]" '(("p" . "\\evil.com/a b/\"é"))) "/%5Cevil.com/a%20b/%22%C3%A9")
  (test "existing escapes kept" (encode-path "/a%20b") "/a%20b")
  (test "pattern ? and # kept" (fill-pattern "/docs?tab=1" '()) "/docs?tab=1")
  (test "captures still encoded with query" (fill-pattern "/x/[s]/?q=1" '(("s" . "a b"))) "/x/a%20b/?q=1")
  (test-error "javascript: destination rejected" (parse-redirects '(("/a" . "javascript:alert(1)"))) "/path or an http(s)")
  (test-error "protocol-relative rejected" (parse-redirects '(("/a" . "//evil.com"))) "/path or an http(s)")
  (test-error "304 rejected" (parse-redirects '(("/a" . ((destination . "/b") (status . 304))))) "3xx")
  (test-error "dest must carry params" (parse-redirects '(("/a/[x]" . "/b"))) "lacks param")
  (test-error "bad status" (parse-redirects '(("/a" . ((destination . "/b") (status . 200))))) "3xx")
  (test-error "relative source" (parse-redirects '(("a" . "/b"))) "starting with /")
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
    (test "page count" (length (build-result-pages r)) 13)  ; chezstro-dx4: + fr/about
    (test "static redirect page" (contains? (page "home/index.html") "content=\"0;url=/\"") #t)
    (test "dynamic redirect expanded" (contains? (page "posts/islands/index.html") "url=/blog/islands/") #t)
    (test "redirect canonical uses site" (contains? (page "posts/islands/index.html") "href=\"https://example.com/blog/islands/\"") #t)
    (test "redirects not in sitemap" (contains? (page "sitemap.xml") "/home") #f)
    (test "home has island runtime" (contains? (page "index.html") "/_chezstro/islands.js") #t)
    (test "post has no island JS" (contains? (page "blog/hello-world/index.html") "islands.js") #f)
    (test "router opted in by layout" (contains? (page "blog/hello-world/index.html") "/_chezstro/router.js") #t)
    (test "router runtime written" (file-exists? (path-join out "_chezstro/router.js")) #t)
    (test "transition names on titles" (contains? (page "blog/hello-world/index.html") "view-transition-name: title-hello-world") #t)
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
  ;; chezstro-6a7: pagination
  (let ([root (make-project "paged"
                '(("chezstro.config.ss" . "((base . \"/docs\"))")
                  ("src/pages/list/[...page].ss" . "(define (get-static-paths) (paginate (iota 5) 2))
(define p (prop 'page))
(format \"~a|~a|~a|~a|~a|~a\" (alist-ref p 'data) (alist-ref p 'current-page) (alist-ref p 'last-page)
        (alist-ref* p 'url 'prev) (alist-ref* p 'url 'next) (alist-ref p 'start))")
                  ("src/pages/num/[page].ss" . "(define (get-static-paths) (paginate '(a b c) 2 '() '((extra . 1))))
(format \"~a ~a\" (alist-ref* (prop 'page) 'url 'current) (prop 'extra))")
                  ("src/pages/t/[tag]/[...page].ss" . "(define (get-static-paths) (paginate '(x) 5 '((tag . \"red\"))))
(alist-ref* (prop 'page) 'url 'first)")
                  ("src/pages/empty/[...page].ss" . "(define (get-static-paths) (paginate '() 3))
(format \"~a\" (alist-ref (prop 'page) 'last-page))")))])
    (define (out rel) (read-file-string (path-join root "dist" rel)))
    (build-site root)
    (test "first page at bare route" (out "list/index.html") "(0 1)|1|3|#f|/docs/list/2/|0")
    (test "middle page" (out "list/2/index.html") "(2 3)|2|3|/docs/list/|/docs/list/3/|2")
    (test "last page partial" (out "list/3/index.html") "(4)|3|3|/docs/list/2/|#f|4")
    (test "[page] numbers page 1 + extra props" (out "num/1/index.html") "/docs/num/1/ 1")
    (test "[page] page 2" (out "num/2/index.html") "/docs/num/2/ 1")
    (test "extra params" (out "t/red/index.html") "/docs/t/red/")
    (test "empty list still has one page" (out "empty/index.html") "1"))
  (test-error "paginate needs a page param"
    (build-site (make-project "nopage" '(("src/pages/[x].ss" . "(define (get-static-paths) (paginate '(1) 1))\n\"\""))))
    "has no [page] or [...page] parameter")
  (test-error "redirect colliding with a page"
    (build-site (make-project "rcoll" '(("chezstro.config.ss" . "((redirects . ((\"/a\" . \"/b\"))))") ("src/pages/a.ss" . "\"a\""))))
    "collides with")
  (let ([root (make-project "rbase" '(("chezstro.config.ss" . "((base . \"/docs\") (redirects . ((\"/x\" . \"/y/\") (\"/ext\" . \"https://e.dev\"))))")
                                        ("src/pages/index.ss" . "\"i\"")))])
    (build-site root)
    (test "redirect target gets base" (contains? (read-file-string (path-join root "dist/x/index.html")) "url=/docs/y/") #t)
    (test "external redirect untouched" (contains? (read-file-string (path-join root "dist/ext/index.html")) "url=https://e.dev") #t))
  ;; chezstro-n2v
  (let ([root (make-project "vt"
                '(("src/pages/a.ss" . "'(html (head (ViewTransitions)) (body \"a\"))")
                  ("src/pages/b.ss" . "'(html (head (ViewTransitions (@ (router #t)))) (body \"b\"))")))])
    (build-site root)
    (let ([a (read-file-string (path-join root "dist/a/index.html"))]
          [b (read-file-string (path-join root "dist/b/index.html"))])
      (test "native transitions without JS" (and (contains? a "@view-transition{navigation:auto}") (not (contains? a "<script"))) #t)
      (test "router marker + script" (and (contains? b "<meta name=\"chezstro-router\" content=\"on\">") (contains? b "router.js")) #t)
      (test "router file only when used" (file-exists? (path-join root "dist/_chezstro/router.js")) #t)))
  (let ([root (make-project "novt" '(("src/pages/a.ss" . "'(html (head) (body))")))])
    (build-site root)
    (test "no router file when unused" (file-exists? (path-join root "dist/_chezstro/router.js")) #f))
  (let ([root (make-project "rfile"
                '(("chezstro.config.ss" . "((format . file) (redirects . ((\"/old/[slug]\" . \"/posts/[slug]/\") (\"/my.post\" . \"/\"))))")
                  ("src/pages/posts/[slug].ss" . "(define (get-static-paths) (list (static-path '((slug . \"a\")))))\n\"p\"")))])
    (build-site root)
    (test "file-format dynamic redirect targets built page" (contains? (read-file-string (path-join root "dist/old/a.html")) "url=/posts/a.html\"") #t)
    (test "dotted source writes a page" (file-exists? (path-join root "dist/my.post.html")) #t))
  (test-error "fractional page size"
    (build-site (make-project "frac" '(("src/pages/[...page].ss" . "(define (get-static-paths) (paginate '(1 2) 2.0))\n\"x\""))))
    "positive exact integer")
  (let ([root (make-project "mdx"
                '(("src/components/Box.ss" . "(define-component (Box) `(div (@ (class \"box\")) (slot)))")
                  ("src/pages/p.mdx" . "---\ntitle: T\n---\n# {,(alist-ref frontmatter 'title)}\n\n:::(Box)\n*in box*\n:::\n")
                  ("src/pages/plain.md" . "{(Box)}\n")
                  ("src/content/notes/a.mdx" . "---\nk: v\n---\nk is {,(alist-ref frontmatter 'k)} {(Box \"b\")}")
                  ("src/pages/n.ss" . "`(div ,@(render-entry (get-entry \"notes\" \"a\")))")))])
    (define (out rel) (read-file-string (path-join root "dist" rel)))
    (build-site root)
    (test "mdx page" (and (contains? (out "p/index.html") "<h1 id=\"t\">T</h1>")
                          (contains? (out "p/index.html") "<div class=\"box\"><p><em>in box</em></p></div>")) #t)
    (test "md page leaves braces" (contains? (out "plain/index.html") "{(Box)}") #t)
    (test "mdx collection entry" (out "n/index.html") "<div><p>k is v <div class=\"box\">b</div></p></div>"))
  ;; chezstro-gl3
  (let* ([files '(("src/content/notes/a.md" . "---\ntitle: A\n---\n")
                  ("src/content/notes/b.md" . "---\ntitle: B\ndraft: true\n---\n")
                  ("src/content/notes/c.md" . "---\ntitle: C\ndraft: \"true\"\n---\n")
                  ("src/pages/[id].ss" . "(define (get-static-paths) (map (lambda (e) (static-path `((id . ,(entry-id e))))) (get-collection \"notes\")))\n(param 'id)")
                  ("src/pages/count.ss" . "(format \"~a\" (length (get-collection \"notes\")))"))]
         [prod (make-project "drafts" files)]
         [dev (make-project "drafts-dev" files)]
         [always (make-project "drafts-on" (cons '("chezstro.config.ss" . "((drafts . #t))") files))])
    (build-site prod)
    (test "drafts skipped in build" (list (file-exists? (path-join prod "dist/a/index.html")) (file-exists? (path-join prod "dist/b/index.html"))) '(#t #f))
    (test "only boolean true is a draft" (file-exists? (path-join prod "dist/c/index.html")) #t)
    (build-site dev #t)
    (test "drafts shown in dev" (file-exists? (path-join dev "dist/b/index.html")) #t)
    (build-site always)
    (test "drafts opt-in" (file-exists? (path-join always "dist/b/index.html")) #t))
  ;; chezstro-czf
  (let ([root (make-project "mdx-pages"
                '(("src/content/n/a.mdx" . "at {,(current-url)} {,(begin (set! leaked 1) \"\")}")
                  ("src/pages/one.ss" . "`(div ,@(render-entry (get-entry \"n\" \"a\")))")
                  ("src/pages/two.ss" . "`(div ,@(render-entry (get-entry \"n\" \"a\")) ,(if (top-level-bound? 'leaked) \"leak\" \"clean\"))")))])
    (define (out rel) (read-file-string (path-join root "dist" rel)))
    (build-site root)
    (test "mdx set! does not leak" (contains? (out "two/index.html") "clean") #t)
    (write-file-string (path-join root "src/content/n/a.mdx") "at {,(current-url)} {,(begin (define leaked 1) \"\")}")
    (build-site root)
    (test "mdx entry rendered per page" (list (contains? (out "one/index.html") "at /one/") (contains? (out "two/index.html") "at /two/")) '(#t #t))
    (test "mdx expressions do not leak definitions" (contains? (out "two/index.html") "clean") #t))
  ;; chezstro-apz
  (let ([root (make-project "fw"
                '(("chezstro.config.ss" . "((import-map . ((\"react\" . \"https://esm.sh/react@19?x=</script>\") (vue . \"/v.js\"))))")
                  ("src/islands/C.js" . "export default () => null;")
                  ("src/pages/index.ss" . "'(html (head (title \"t\")) (body (island (@ (component \"C\") (framework \"react\") (client \"only\")))))")))])
    (build-site root)
    (let ([html (read-file-string (path-join root "dist/index.html"))])
      (test "import map first in head, escaped"
            (string-prefix? "<!DOCTYPE html><html><head><script type=\"importmap\">{\"imports\":{\"react\":\"https://esm.sh/react@19?x=\\u003c/script\\u003e\",\"vue\":\"/v.js\"}}</script><title>" html)
            #t))
    (test "adapters written" (map (lambda (f) (file-exists? (path-join root "dist/_chezstro/frameworks" f))) '("react.js" "vue.js" "svelte.js" "preact.js" "solid.js"))
          '(#t #t #t #t #t)))
  (test-error "import-map validated"
    (build-site (make-project "fw-bad" '(("chezstro.config.ss" . "((import-map . (\"react\")))") ("src/pages/index.ss" . "'(html (head) (body))"))))
    "import-map must be")
  ;; chezstro-c8s
  (test "parse-ipv6"
        (map (lambda (h) (let ([b (parse-ipv6 h)]) (and b (bytevector->u8-list b))))
             '("::1" "[::]" "2001:db8::ff00:42:8329" "::ffff:127.0.0.1" "1:2:3" "1::2::3" "12345::" "g::1"))
        '((0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1)
          (0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0)
          (32 1 13 184 0 0 0 0 0 0 255 0 0 66 131 41)
          (0 0 0 0 0 0 0 0 0 0 255 255 127 0 0 1)
          #f #f #f #f))
  (test "host-for-url" (map host-for-url '("127.0.0.1" "::1" "[::1]")) '("127.0.0.1" "[::1]" "[::1]"))
  ;; chezstro-px0
  (test "route-match" (map (lambda (f p) (route-match (file->route f) p 'directory))
                           '("blog/[slug].ss" "api/[id].json.ss" "d/[...r].ss" "about.ss" "a/[x].ss")
                           '("/blog/hi/" "/api/7.json" "/d/a/b" "/nope/" "/a/../x/"))
        '(((slug . "hi")) ((id . "7")) ((r . "a/b")) #f #f))
  (test "matching order" (map route-file (sort-routes-for-matching (map file->route '("[...all].ss" "[x].ss" "fixed.ss"))))
        '("fixed.ss" "[x].ss" "[...all].ss"))
  (test "parse-query" (parse-query "a=1&b=x+y%21&c&&d=%E2%9C%93") '(("a" . "1") ("b" . "x y!") ("c" . "") ("d" . "✓")))
  (test "url-encode" (url-encode "a b/é?") "a%20b%2F%C3%A9%3F")
  (let* ([root (make-project "ssr"
                 '(("chezstro.config.ss" . "((output . server) (base . \"/app\"))")
                   ("src/pages/static.ss" . "(define prerender #t)\n\"s\"")
                   ("src/pages/u/[name].ss" . "(set-cookie! \"k\" \"v;1\" '((same-site . \"Lax\")))
                      `(p ,(param 'name) \" \" ,(request-query \"q\") \" \" ,(request-header \"X-Test\") \" \" ,(request-cookie \"c\"))")
                   ("src/pages/post.ss" . "(if (string=? (request-method) \"POST\") (redirect \"/app/\" 303) (begin (set-status! 418) \"teapot\"))")
                   ("src/pages/form.ss" . "(request-form \"n\")")
                   ("src/pages/inj.ss" . "(set-header! \"X\" \"a\\r\\nB: c\")")))]
         [r (build-site root)]
         [p (build-result-project r)])
    (define (go method raw file params . extra)
      (let ([route (find (lambda (rt) (string=? (route-file rt) file)) (project-on-demand p))]
            [headers (if (pair? extra) (car extra) '())]
            [body (if (and (pair? extra) (pair? (cdr extra))) (string->utf8 (cadr extra)) (make-bytevector 0))])
        (render-on-demand p route params (make-request method (decode-url-path raw) raw headers body))))
    (test "server output: prerender #t still static" (file-exists? (path-join root "dist/static/index.html")) #t)
    (test "on-demand pages not written" (file-exists? (path-join root "dist/u")) #f)
    (test "on-demand routes listed" (map route-file (build-result-on-demand r)) '("form.ss" "inj.ss" "post.ss" "u/[name].ss"))
    (let ([res (go "GET" "/u/ada/?q=1%202" "u/[name].ss" '((name . "ada")) '(("x-test" . "yes") ("cookie" . "a=1; c=z")))])
      (test "request helpers" (contains? (response-body res) "<p>ada 1 2 yes z</p>") #t)
      (test "cookie header encoded" (cdr (assoc "Set-Cookie" (response-headers res))) "k=v%3B1; Path=/; SameSite=Lax")
      (test "html content type" (cdr (assoc "Content-Type" (response-headers res))) "text/html; charset=utf-8"))
    (test "redirect response" (let ([res (go "POST" "/post/" "post.ss" '())]) (list (response-status res) (response-headers res)))
          '(303 (("Location" . "/app/"))))
    (test "set-status!" (response-status (go "GET" "/post/" "post.ss" '())) 418)
    (test "form body" (response-body (go "POST" "/form/" "form.ss" '() '(("content-type" . "application/x-www-form-urlencoded")) "n=J%C3%BC+x"))
          "Jü x")
    (test-error "form needs urlencoded" (go "POST" "/form/" "form.ss" '() '() "n=1") "x-www-form-urlencoded")
    (test-error "header injection rejected" (go "GET" "/inj/" "inj.ss" '()) "CR, LF"))
  ;; chezstro-dkj
  (let* ([root (make-project "dev-out" '(("src/content/posts/a.md" . "---\ntitle: A\ndraft: true\n---\nx")
                                        ("src/pages/index.ss" . "`(p ,(number->string (length (get-collection \"posts\"))))")))]
         [_ (build-site root)]
         [before (directory-list (path-join root "dist"))]
         [r (parameterize ([build-out-dir-override (dev-out-dir root)]) (build-site root #t))])
    (test "dev builds into the cache, leaving the build's dist/ alone"
          (list (build-result-out-dir r) (equal? (directory-list (path-join root "dist")) before)
                (contains? (read-file-string (path-join root "dist/index.html")) "<p>1</p>")
                (contains? (read-file-string (path-join (dev-out-dir root) "index.html")) "<p>1</p>"))
          (list (path-join root ".chezstro-cache" "dev") #t #f #t)))
  ;; chezstro-hxn
  (let* ([root (make-project "ssr2"
                 '(("chezstro.config.ss" . "((output . server) (i18n . ((locales \"en\" \"fr\") (default-locale . \"en\") (fallback . ((\"fr\" . \"en\")))))))")
                   ("src/pages/404.ss" . "\"custom 404\"")
                   ("src/pages/dash.ss" . "(define prerender #t)\n\"en dash\"")
                   ("src/pages/fr/dash.ss" . "\"fr dash\"")
                   ("src/pages/sub.ss" . "(set-cookie! \"s\" \"1\") (set-header! \"X-A\" \"a\") (redirect \"/thanks/\" 303)")
                   ("src/pages/frame.ss" . "(set-header! \"Content-Length\" \"0\")")
                   ("src/pages/cookie.ss" . "(request-cookie \"t\")")))]
         [r (build-site root)]
         [p (build-result-project r)])
    (define (go method raw file . headers)
      (let ([route (find (lambda (rt) (string=? (route-file rt) file)) (project-on-demand p))])
        (render-on-demand p route '() (make-request method (decode-url-path raw) raw (if (pair? headers) (car headers) '()) (make-bytevector 0)))))
    (test "404 always prerendered" (file-exists? (path-join root "dist/404.html")) #t)
    (test "no fallback over on-demand page" (file-exists? (path-join root "dist/fr/dash/index.html")) #f)
    (test "headers kept with redirect" (response-headers (go "POST" "/sub/" "sub.ss"))
          '(("Set-Cookie" . "s=1; Path=/") ("X-A" . "a") ("Location" . "/thanks/")))
    (test-error "framing headers rejected" (go "GET" "/frame/" "frame.ss") "sets this header itself")
    (test "cookie + kept" (response-body (go "GET" "/cookie/" "cookie.ss" '(("cookie" . "t=a+b%3D")))) "a+b=")
    ;; chezstro-cgd
    (test "a locale's missing on-demand page falls back to the fallback locale's"
          (map (lambda (path) (on-demand-fallback p path "/")) '("/fr/cookie/" "/fr/nope/" "/cookie/" "/fr/dash/" "/fr/"))
          '("/cookie/" #f #f #f #f)))
  ;; chezstro-cgd
  (let* ([root (make-project "i18n-od-base"
                 '(("chezstro.config.ss" . "((base . \"/b/\") (i18n . ((locales \"en\" \"fr\") (default-locale . \"en\") (fallback . ((\"fr\" . \"en\"))))))")
                   ("src/pages/index.ss" . "`(p (a (@ (href \"/b/fr/live/\")) \"live\") (a (@ (href \"/b/fr/gone/deep/\")) \"gone\"))")
                   ("src/pages/fr/index.ss" . "\"fr\"")
                   ("src/pages/live.ss" . "(define prerender #f)\n\"live\"")
                   ;; chezstro-cgd: review fixes
                   ("src/pages/[slug].ss" . "(define prerender #f)\n\"slug\"")
                   ("src/pages/api/[id].json.ss" . "(define prerender #f)\n(define (GET) \"{}\")")
                   ("src/pages/about.ss" . "`(p (a (@ (href \"/b/fr/api/3.json\")) \"api\"))")))]
         [p (build-result-project (build-site root))])
    (test "with a base, the fallback keeps it, straight to the canonical URL"
          (map (lambda (path) (on-demand-fallback p path "/b/")) '("/b/fr/live/" "/fr/live/" "/b/fr/live"))
          '("/b/live/" #f "/b/live/"))
    ;; chezstro-cgd: //evil.com would be another host
    (test "no fallback for a path with an empty segment"
          (map (lambda (path) (on-demand-fallback p path "/b/")) '("/b/fr//evil.com/" "/b/fr//live/" "/b/fr/evil.com/"))
          '(#f #f "/b/evil.com/"))
    (test "endpoints don't fall back"
          (on-demand-fallback p "/b/fr/api/3.json" "/b/")
          #f)
    (let-values ([(problems pages) (check-site root)])
      (test "check: a link to a fallback locale's on-demand page is fine, not to an endpoint"
            (map problem-message problems)
            '("broken link /b/fr/api/3.json" "broken link /b/fr/gone/deep/"))))
  (let ([root (make-project "i18n-file"
                '(("chezstro.config.ss" . "((format . file) (i18n . ((locales \"en\" \"fr\") (default-locale . \"en\") (prefix-default-locale . #t))))")
                  ("src/pages/en/index.ss" . "(locale-url \"fr\")")))])
    (build-site root)
    (test "file-format locale home urls" (list (read-file-string (path-join root "dist/en.html"))
                                               (contains? (read-file-string (path-join root "dist/index.html")) "url=/en.html"))
          '("/fr.html" #t)))
  (test "link definition after a fence" (contains? (sxml->html (markdown->sxml "```\ncode\n```\n[x]: /u\n\n[x]")) "<a href=\"/u\">x</a>") #t)
  ;; chezstro-3kh
  (let ([root (make-project "prerender-expr"
                '(("chezstro.config.ss" . "((dynamic-pages . #t))")
                  ("src/pages/a.ss" . "(define prerender (not (config-ref 'dynamic-pages #f)))\n\"a\"")
                  ("src/pages/b.ss" . "(define prerender (config-ref 'dynamic-pages #f))\n\"b\"")))])
    (test "prerender expressions" (map route-file (build-result-on-demand (build-site root))) '("a.ss")))
  (test-error "prerender must be boolean"
    (build-site (make-project "prerender-bad" '(("src/pages/a.ss" . "(define prerender \"no\")\n\"a\""))))
    "prerender must be #t or #f")
  (test-error "prerender errors name the file"
    (build-site (make-project "prerender-err" '(("src/pages/a.ss" . "(define prerender (car '()))\n\"a\""))))
    "a.ss")
  (let ([root (make-project "hook-toggle"
                '(("chezstro.config.ss" . "((site . \"https://e.x\") (integrations . (\"p.ss\")))")
                  ("p.ss" . "(integration \"p\" 'config (lambda (c) (append '((sitemap . #f) (integrations . (\"p.ss\" \"q.ss\"))) c)))")
                  ("q.ss" . "(integration \"q\" 'config (lambda (c) (cons '(q-ran . #t) c)) 'build-done (lambda (out pages) (write-file-string (path-join out \"q.txt\") (if (config-ref 'q-ran #f) \"q\" \"?\"))))")
                  ("src/pages/index.ss" . "\"x\"")))])
    (build-site root)
    (test "config hook disables sitemap" (file-exists? (path-join root "dist/sitemap.xml")) #f)
    (test "config hook adds an integration (its config hook runs)" (read-file-string (path-join root "dist/q.txt")) "q"))
  (test-error "request helpers need on-demand"
    (build-site (make-project "ssr-static" '(("src/pages/index.ss" . "(request-query \"x\")"))))
    "only available in pages rendered on demand")
  (test-error "redirect status" (redirect "/x" 200) "status must be")
  ;; chezstro-x8u
  (let* ([plugin "(integration \"probe\"
                    'config (lambda (c) (cons '(site . \"https://hooked.example\") c))
                    'build-start (lambda (out) (write-file-string (path-join out \"started.txt\") \"yes\"))
                    'transform-markdown (lambda (nodes) (append nodes '((p \"appended\"))))
                    'transform-html (lambda (html url) (string-replace-all html \"</body>\" (string-append \"<!-- \" url \" --></body>\")))
                    'build-done (lambda (out pages) (write-file-string (path-join out \"pages.txt\") (format \"~a\" (length pages))))
                    'dev-request (lambda (m p) (and (string=? p \"/api/ping\") (list 200 \"application/json\" \"{}\"))))"]
         [second "(integration \"second\" 'transform-html (lambda (html url) (string-append html \"<!-- second -->\")))"]
         [root (make-project "plugins"
                 `(("chezstro.config.ss" . "((integrations . (\"src/integrations/probe.ss\" \"src/integrations/second.ss\")))")
                   ("src/integrations/probe.ss" . ,plugin)
                   ("src/integrations/second.ss" . ,second)
                   ("src/pages/index.md" . "# Hi")
                   ("src/pages/data.json.ss" . "\"{}\"")))])
    (define (out rel) (read-file-string (path-join root "dist" rel)))
    (build-site root)
    (test "config hook (site set -> sitemap written)" (contains? (out "sitemap.xml") "https://hooked.example/") #t)
    (test "build-start + build-done" (list (out "started.txt") (out "pages.txt")) '("yes" "2"))
    (test "transform-markdown" (contains? (out "index.html") "<p>appended</p>") #t)
    (test "transform-html runs in order" (contains? (out "index.html") "<!-- / --></body></html><!-- second -->") #t)
    (test "transform-html only on html" (out "data.json") "{}")
    (test "dev-request middleware" (list (dev-middleware "GET" "/api/ping") (dev-middleware "GET" "/x"))
          '((200 "application/json" "{}") #f)))
;; chezstro-ase
  (let* ([root (make-project "devhook"
                 '(("chezstro.config.ss" . "((integrations . (\"src/integrations/h.ss\")))")
                   ("src/integrations/h.ss" . "(integration \"h\" 'dev-request (lambda (m p) (list 200 \"text/plain\" (format \"~a ~a\" (dev-mode?) (length (get-collection \"notes\"))))))")
                   ("src/content/notes/a.md" . "---\ntitle: A\n---\nx")
                   ("src/content/notes/b.md" . "---\ntitle: B\ndraft: true\n---\nx")
                   ("src/pages/index.ss" . "\"x\"")))]
         [p (open-project root #t)])
    (test "dev-request hooks run as pages do in dev: drafts included"
          (caddr (dev-middleware "GET" "/x" p))
          "#t 2")
    ;; chezstro-ase
    (test "a project without dev-request hooks answers nothing"
          (dev-middleware "GET" "/x" (open-project (make-project "devhook-none" '(("src/pages/index.ss" . "\"x\""))) #t))
          #f))
  (let ([root (make-project "nositemap" '(("chezstro.config.ss" . "((site . \"https://e.x\") (sitemap . #f))")
                                          ("src/pages/index.ss" . "\"x\"")))])
    (build-site root)
    (test "sitemap opt-out" (file-exists? (path-join root "dist/sitemap.xml")) #f))
  (test-error "unknown hook" (integration "x" 'bogus (lambda () 1)) "unknown hook")
  (test-error "hook must be a procedure" (integration "x" 'build-done 5) "must be a procedure")
  (test-error "file must return an integration"
    (build-site (make-project "badplug" '(("chezstro.config.ss" . "((integrations . (\"p.ss\")))") ("p.ss" . "42")
                                          ("src/pages/index.ss" . "\"x\""))))
    "must evaluate to")
  (test-error "hook errors name the integration"
    (build-site (make-project "throwplug" '(("chezstro.config.ss" . "((integrations . (\"p.ss\")))")
                                            ("p.ss" . "(integration \"boom\" 'build-start (lambda (o) (error 'x \"kaput\")))")
                                            ("src/pages/index.ss" . "\"x\""))))
    "integration boom")
  (test-error "unknown built-in" (build-site (make-project "unkplug" '(("chezstro.config.ss" . "((integrations . (\"nope\")))")
                                                                    ("src/pages/index.ss" . "\"x\""))))
    "unknown built-in")
  ;; chezstro-dx4
  (let* ([cfg "((site . \"https://ex.com\") (base . \"/b\") (i18n . ((locales \"en\" \"fr\" \"pt-br\") (default-locale . \"en\") (fallback . ((\"fr\" . \"en\"))))))"]
         [page "`(html (@ (lang ,(current-locale))) (body (a (@ (href ,(locale-url \"fr\")))) (a (@ (href ,(locale-url \"en\")))) (a (@ (href ,(locale-url \"pt-br\" \"/about/\"))))))"]
         [root (make-project "i18n"
                 `(("chezstro.config.ss" . ,cfg)
                   ("src/pages/index.ss" . ,page)
                   ("src/pages/about.ss" . ,page)
                   ("src/pages/fr/index.ss" . ,page)
                   ("src/pages/pt-br/about.ss" . ,page)))])
    (define (out rel) (read-file-string (path-join root "dist" rel)))
    (build-site root)
    (test "default locale page" (contains? (out "about/index.html") "<html lang=\"en\"><body><a href=\"/b/fr/about/\"></a><a href=\"/b/about/\"></a><a href=\"/b/pt-br/about/\"></a>") #t)
    (test "prefixed locale page" (contains? (out "fr/index.html") "<html lang=\"fr\"><body><a href=\"/b/fr/\"></a><a href=\"/b/\"></a>") #t)
    (test "fallback redirect" (contains? (out "fr/about/index.html") "url=/b/about/") #t)
    (test "no fallback without mapping" (file-exists? (path-join root "dist/pt-br/index.html")) #f)
    (test "sitemap hreflang"
          (let ([sm (out "sitemap.xml")])
            (list (contains? sm "xmlns:xhtml=\"http://www.w3.org/1999/xhtml\"")
                  (contains? sm "<url><loc>https://ex.com/b/about/</loc><xhtml:link rel=\"alternate\" hreflang=\"en\" href=\"https://ex.com/b/about/\"/><xhtml:link rel=\"alternate\" hreflang=\"pt-br\" href=\"https://ex.com/b/pt-br/about/\"/></url>")
                  (contains? sm "fr/about")))
          '(#t #t #f)))
  (let ([root (make-project "i18n-prefix"
                '(("chezstro.config.ss" . "((i18n . ((locales \"en\" \"de\") (default-locale . \"en\") (prefix-default-locale . #t))))")
                  ("src/pages/en/index.ss" . "`(p ,(current-locale) ,(locale-url \"de\"))")))])
    (build-site root)
    (test "prefixed default locale" (contains? (read-file-string (path-join root "dist/en/index.html")) "<p>en/de/</p>") #t)
    (test "root redirects to default locale" (contains? (read-file-string (path-join root "dist/index.html")) "url=/en/") #t))
  (test-error "default-locale must be listed"
    (build-site (make-project "i18n-bad" '(("chezstro.config.ss" . "((i18n . ((locales \"en\") (default-locale . \"fr\"))))")
                                          ("src/pages/index.ss" . "\"x\""))))
    "must be one of")
  (test-error "unknown locale in locale-url"
    (build-site (make-project "i18n-bad2" '(("chezstro.config.ss" . "((i18n . ((locales \"en\") (default-locale . \"en\"))))")
                                           ("src/pages/index.ss" . "(locale-url \"xx\" \"/\")"))))
    "unknown locale")
  ;; chezstro-s5o
  (test "scan-tags skips script bodies and comments"
        (map car (scan-tags "<!-- <a href=x> --><p id=a class='b c'>t</p><script>\"<a href=y>\"</script><img src=\"a&amp;b.png\" alt>"))
        '(p script img))
  (test "attribute entities decoded" (cdr (assq 'src (cdr (caddr (scan-tags "<x><y><img src=\"a&amp;b.png\" alt>"))))) "a&b.png")
  (let ([root (make-project "check"
                '(("chezstro.config.ss" . "((site . \"https://ex.com\") (base . \"/docs\") (redirects . ((\"/old\" . \"/a/\"))))")
                  ("public/logo.png" . "x")
                  ("src/pages/index.ss" . "'(html (body (h2 (@ (id \"top-sec\")) \"T\") (h3 (@ (id \"dup\"))) (p (@ (id \"dup\")))
                     (a (@ (href \"/docs/a/\")) \"ok\") (a (@ (href \"a/#sec\")) \"ok rel+anchor\")
                     (a (@ (href \"#top-sec\")) \"ok\") (a (@ (href \"/docs/old\")) \"ok redirect\")
                     (a (@ (href \"https://ex.com/docs/a/\")) \"ok abs\") (a (@ (href \"https://other.com/x\")) \"external\")
                     (a (@ (href \"mailto:a@b.c\")) \"m\") (img (@ (src \"/docs/logo.png\") (alt \"\")))
                     (a (@ (href \"/docs/missing/\")) \"broken\") (a (@ (href \"/a/\")) \"missing base\") (a (@ (href \"/blog/\")) \"outside base, not ours: skipped\")
                     (a (@ (href \"/docs/a/#nope\")) \"bad anchor\") (img (@ (src \"/docs/logo.png\")))
                     (img (@ (srcset \"/docs/logo.png 1x, /docs/gone.png 2x\") (alt \"x\")))))")
                  ("src/pages/a.ss" . "'(html (body (h2 (@ (id \"sec\"))) (a (@ (href \"../\")) \"up\") (a (@ (href \"../a/\")) \"self\")))")))])
    (let-values ([(problems pages) (check-site root)])
      (test "check finds exactly the seeded problems"
            (map (lambda (p) (list (problem-file p) (problem-message p))) problems)
            '(("index.html" "duplicate id \"dup\"")
              ("index.html" "broken link /docs/missing/")
              ("index.html" "link /a/ is missing the base /docs (did you mean /docs/a/?)")
              ("index.html" "link /docs/a/#nope: no id \"nope\" on /a/")
              ("index.html" "<img src=\"/docs/logo.png\"> has no alt attribute")
              ("index.html" "broken link /docs/gone.png")))
      (test "check leaves no output" (list (file-exists? (path-join root "dist")) (file-exists? (path-join root ".chezstro-cache/check"))) '(#f #f))))
  ;; chezstro-drk
  (let ([root (make-project "check-dslash"
                '(("chezstro.config.ss" . "((i18n . ((locales \"en\" \"es\") (default-locale . \"en\") (fallback . ((\"es\" . \"en\"))))))")
                  ("src/pages/index.ss" . "'(html (body (a (@ (href \"/a//\")) \"file: served\") (a (@ (href \"//cdn.example/x\")) \"other host\")
                                                   (a (@ (href \"/es/live/\")) \"fallback\") (a (@ (href \"/es//live/\")) \"fallback, refused\")))")
                  ("src/pages/a.ss" . "'(p \"a\")")
                  ("src/pages/es/index.ss" . "'(p \"es\")")
                  ("src/pages/live.ss" . "(define prerender #f)\n'(p \"live\")")
                  ;; chezstro-zeh: on-demand routes answer //, as the server does
                  ("src/pages/blog/[slug].ss" . "(define prerender #f)\n'(p \"post\")")
                  ("src/pages/links.ss" . "'(p (a (@ (href \"/blog//x/\")) \"x\") (a (@ (href \"/live//\")) \"y\"))")))])
    (let-values ([(problems pages) (check-site root)])
      (test "check reports a // link that only a locale fallback would answer (the server refuses // there)"
            (map problem-message problems)
            '("broken link /es//live/ (write it with one /)"))))
  ;; chezstro-2tg.7
  (let ([root (make-project "check-static"
                '(("src/components/Card.ss" . "(define-component (Card title [href \"#\"]) `(a (@ (href ,href)) ,title (slot)))\n(define-component (Open) `(i ,(prop-ref props 'x)))\n(define-component (Bad) `(p ,(strng-upcase \"x\")))\n(define (helper x) x)")
                  ("src/pages/index.ss" . "(define items (list 1 2))\n(define (fmt x) (numbr->string x))\n`(html (head (title \"t\")) (body (Card (@ (titel \"D\") (href \"/\")) (p \"x\")) (Open (@ (anything 1))) (Card (@ (title \"ok\"))) ,(helper (length items)) ,(let ([y 1]) y) ,(lenght items)))")
                  ("src/pages/ok.ss" . "(define-record-type pt (fields a))\n(define p (make-pt 1))\n`(p ,(pt-a p) ,(config-ref 'base \"/\") ,url)")))])
    (let-values ([(problems pages) (check-site root)])
      (test "check reads the source: undefined names, unknown props, even when the build fails"
            (map (lambda (p) (list (problem-file p) (if (string-prefix? "the build failed" (problem-message p)) (contains? (problem-message p) "lenght is not bound") (problem-message p)))) problems)
            '(("src/pages/index.ss" "`numbr->string` isn't defined (did you mean `number->string`?)")
              ("src/pages/index.ss" "`lenght` isn't defined (did you mean `length`?)")
              ("src/pages/index.ss" "Card has no prop `titel` (did you mean `title`?) (its props: title href)")
              ("src/components/Card.ss" "`strng-upcase` isn't defined (did you mean `string-upcase`?)")
              ("build" #t)))))
  ;; chezstro-2tg.7: no false reports
  (let ([root (make-project "check-static-ok"
                '(("src/components/Card.ss" . "(define-component (Card title [href \"#\"]) `(a (@ (href ,href)) ,title))\n(define-component (nav items) `(nav (@ (class \"m\") (aria-label \"x\")) ,@items))\n(define-component (Btn [label (prop-ref props 'text \"\")]) `(button ,label))")
                  ("src/pages/index.ss" . "(define t \"x\")\n(define extra '((href \"/\")))\n`(html (head (title \"t\")) (body (Card (@ (title ,t) ,@extra)) (Btn (@ (text \"Go\"))) (nav (@ (items ()))) ))")
                  ("src/pages/local.ss" . "(define-component (Card name) `(b ,name))\n`(p (Card (@ (name \"n\"))))")
                  ("src/pages/_drafts/wip.ss" . "(not-yet-written)")
                  ("src/pages/.#index.ss" . "(editor-lock)")
                  ("dist/notes.txt" . "mine")
                  ;; a page expanded at top level keeps its macros to itself
                  ("src/pages/m1.ss" . "(import (chezscheme))\n(define (my-local x) x)\n(define-syntax string-upcase (syntax-rules () [(_ x) (my-local x)]))\n`(p ,(string-upcase \"a\"))")
                  ("src/pages/m2.ss" . "`(p ,(string-upcase \"b\"))")))])
    (let-values ([(problems pages) (check-site root)])
      (test "check: spliced attrs, own element name, local components, defaults reading props, _ and dot files, a foreign dist/"
            (map problem-message problems) '())))
  ;; chezstro-xm6
  (let ([root (make-project "check-keep" '(("src/pages/index.ss" . "\"x\"")
                                           (".chezstro-cache/check/notes.txt" . "important")))])
    (test-error "check refuses unmarked scratch" (check-site root) "not created by chezstro")
    (test "and leaves it alone" (read-file-string (path-join root ".chezstro-cache/check/notes.txt")) "important"))
  (let ([root (make-project "check-more"
                '(("chezstro.config.ss" . "((redirects . ((\"/old\" . \"/gone/\") (\"/q\" . \"/?tab=1\"))))")
                  ("public/a.jpg" . "x")
                  ("src/pages/index.ss" . "'(img (@ (alt \"\") (srcset \"https://cdn.x/w_1,h_1/a.jpg 1x, /a.jpg 2x,/nope.jpg 3x\")))")))])
    (let-values ([(problems pages) (check-site root)])
      (test "srcset commas + redirect destinations"
            (map problem-message problems)
            '("broken link /nope.jpg" "broken link /gone/"))))
  (let ([root (make-project "redir-utf8"
                '(("chezstro.config.ss" . "((redirects . ((\"/old/[s]\" . \"/p/[s]/\"))))")
                  ("src/pages/p/[s].ss" . "(define (get-static-paths) (list (static-path '((s . \"café\")))))\n\"p\"")))])
    (build-site root)
    (test "dynamic redirect file uses decoded path" (file-exists? (path-join root "dist/old/café/index.html")) #t)
    (test "redirect target encoded" (contains? (read-file-string (path-join root "dist/old/café/index.html")) "/p/caf%C3%A9/") #t))
  (test-error "check surfaces schema errors"
    (check-site (make-project "check-schema"
                  '(("src/content/config.ss" . "(define-collection \"n\" (title string))")
                    ("src/content/n/a.md" . "---\nx: 1\n---\n")
                    ("src/pages/index.ss" . "(length (get-collection \"n\"))"))))
    "title")
;; chezstro-wy2
  (let* ([files '(("src/pages/index.ss" . "'(Image (@ (src \"https://x.dev/a.png\") (alt \"r\") (width 10)))"))]
         [img (lambda (name dev?) (let ([root (make-project name files)]) (build-site root dev?) (read-file-string (path-join root "dist/index.html"))))])
    (test "in dev, the Image component marks its images for the toolbar's audit; a build doesn't"
          (list (contains? (img "img-dev" #t) "data-image-component") (contains? (img "img-build" #f) "data-image-component"))
          '(#t #f)))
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
    "src/islands/Nope.js (or .ts, .tsx, .jsx, .ss) does not exist")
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

;; ------------------------------------------------------------ serving
;; chezstro-r4d.4
(group "serving"
  (test "sizes" (map parse-size '(100 "512K" "10M" "1g" " 3 ")) (list 100 524288 10485760 1073741824 3))
  (test-error "bad size" (parse-size "lots") "max-body")
  (test-error "zero size" (parse-size 0) "max-body")
  (test "http-date epoch" (http-date 0) "Thu, 01 Jan 1970 00:00:00 GMT")
  (test "http-date" (http-date 1700000000) "Tue, 14 Nov 2023 22:13:20 GMT")
  (test "hashed assets are immutable" (static-cache-control "/" "/_assets/dusk.3knroetu.800w.avif") "public, max-age=31536000, immutable")
  (test "under a base" (static-cache-control "/docs/" "/docs/_assets/a.0123abcd.webp") "public, max-age=31536000, immutable")
  (test "pages revalidate" (static-cache-control "/" "/about/") "public, max-age=0, must-revalidate")
  (test "not a prefix match" (static-cache-control "/" "/x/_assets/a.0123abcd.webp") "public, max-age=0, must-revalidate")
  ;; chezstro-r4d.8
  ;; chezstro-r4d.9
  (test-error "public/_assets is reserved"
    (build-site (make-project "pub-assets" '(("public/_assets/logo.png" . "x") ("src/pages/index.ss" . "\"x\""))))
    "public/_assets/ is reserved")
  (test "ip literals" (map ip-literal? '("::" "fe80::1" "::ffff:1.2.3.4" "name:80" "a:b" "1.2.3" "256.0.0.1" "10.0.0.1")) '(#t #t #t #f #f #f #f #t)))

;; chezstro-pfu.1
(group "middleware"
  (test "sequence order" (let* ([log '()]
                                [mw (lambda (tag) (lambda (next) (set! log (cons tag log)) (let ([r (next)]) (set! log (cons (string-append "/" tag) log)) r)))]
                                [r ((sequence (mw "a") (mw "b")) (lambda () (set! log (cons "page" log)) (response "x")))])
                           (list (response-body r) (reverse log)))
        '("x" ("a" "b" "page" "/b" "/a")))
  (test "sequence carries a rewrite" ((sequence (lambda (next) (next "/r")) (lambda (next) (next))) (case-lambda [() "plain"] [(p) p])) "/r")
  (test "response-with-header" (response-headers (response-with-header (response "x" 200 '(("X-A" . "1") ("Set-Cookie" . "a=1"))) "x-a" "2"))
        '(("Set-Cookie" . "a=1") ("x-a" . "2")))
  (test-error "response-with-header checks" (response-with-header (response "x") "X" "a\nb") "CR, LF")
  (let* ([root (make-project "mw"
                 '(("chezstro.config.ss" . "((output . server))")
                   ("src/middleware.ss" . "
(define (auth next)
  (local-set! 'user (if (on-demand?) (request-cookie \"user\") \"build\"))
  (cond
    [(and (on-demand?) (string-prefix? \"/admin\" (request-path)) (not (local-ref 'user)))
     (set-cookie! \"seen\" \"1\")
     (redirect \"/login/\")]
    [(and (on-demand?) (string=? (request-path) \"/old/\")) (next \"/hello/\")]
    [(and (on-demand?) (string=? (request-path) \"/gone/\")) (next \"/nowhere/\")]
    [(and (on-demand?) (string=? (request-path) \"/file/\")) (next \"/static/\")]
    [else (next)]))
(define (stamp next)
  (let ([r (next)])
    (response-with-header r \"X-Frame-Options\" \"DENY\")))
(define on-request (sequence stamp auth))")
                   ("src/pages/hello.ss" . "(set-header! \"X-Page\" \"1\") `(p \"hi \" ,(local-ref 'user \"anon\") \" \" ,(request-path))")
                   ("src/pages/admin.ss" . "\"secret\"")
                   ("src/pages/old.ss" . "\"old page\"")
                   ("src/pages/gone.ss" . "\"x\"")
                   ("src/pages/file.ss" . "\"x\"")
                   ("src/pages/api.json.ss" . "(response \"{}\" 201 '((\"Content-Type\" . \"application/json\")))")
                   ("src/pages/static.ss" . "(define prerender #t)\n`(p \"built by \" ,(local-ref 'user))")
                   ("src/pages/doc.md" . "# Doc")))]
         [r (build-site root)]
         [p (build-result-project r)]
         [out (build-result-out-dir r)])
    (define (go raw file . headers)
      (let ([route (find (lambda (rt) (string=? (route-file rt) file)) (project-on-demand p))])
        (render-on-demand p route '() (make-request "GET" (decode-url-path raw) raw (if (pair? headers) (car headers) '()) (make-bytevector 0))
                          (rewrite-matcher p out "/"))))
    (define (hdr res name) (let ([h (assoc name (response-headers res))]) (and h (cdr h))))
    (test "prerendered page sees locals" (contains? (read-file-string (path-join out "static/index.html")) "built by build") #t)
    (test "markdown runs middleware" (file-exists? (path-join out "doc/index.html")) #t)
    (let ([res (go "/hello/" "hello.ss" '(("cookie" . "user=ada")))])
      (test "locals reach the page" (contains? (response-body res) "hi ada /hello/") #t)
      (test "after next: header added" (hdr res "X-Frame-Options") "DENY")
      (test "page headers kept" (hdr res "X-Page") "1")
      (test "content type kept" (hdr res "Content-Type") "text/html; charset=utf-8"))
    (let ([res (go "/admin/" "admin.ss")])
      (test "short-circuit redirect" (list (response-status res) (hdr res "Location") (hdr res "Set-Cookie") (hdr res "X-Frame-Options"))
            '(302 "/login/" "seen=1; Path=/" "DENY")))
    (test "authorized" (response-body (go "/admin/" "admin.ss" '(("cookie" . "user=x")))) "secret")
    (let ([res (go "/old/" "old.ss")])
      (test "rewrite renders the other route" (contains? (response-body res) "<p>hi  /hello/</p>") #t)
      (test "rewrite keeps status" (response-status res) 200))
    (test "rewrite to nothing is a 404" (response-status (go "/gone/" "gone.ss")) 404)
    (test "rewrite to a built file" (contains? (utf8->string (response-body (go "/file/" "file.ss"))) "built by build") #t)
    (let ([res (go "/api.json" "api.json.ss")])
      (test "endpoint response through middleware" (list (response-status res) (hdr res "Content-Type") (hdr res "X-Frame-Options"))
            '(201 "application/json" "DENY"))))
  ;; review findings: rewrites get a fresh page state, the target's own
  ;; content type, slash-less targets, base-prefixed targets
  (let* ([root (make-project "mw-rw2"
                 '(("chezstro.config.ss" . "((output . server) (base . \"/docs\"))")
                   ("src/middleware.ss" . "
(define (on-request next)
  (if (on-demand?) (dynamic next) (next)))
(define (dynamic next)
  (set-header! \"X-Mw\" \"1\")
  (let ([r (next)])
    (cond
      [(= (response-status r) 404) (next \"/docs/ok/\")]
      [(string=? (request-path) \"/c/\") (next \"/docs/api.json\")]
      [(string=? (request-path) \"/s/\") (next \"/docs/about\")]
      [(string=? (request-path) \"/t/\") (set-status! 418) (set-header! \"Content-Type\" \"text/plain\") r]
      [(string=? (request-path) \"/peek/\") (response (format \"~s\" (response-headers r)))]
      [else r])))")
                   ("src/pages/missing.ss" . "(set-status! 404) (set-cookie! \"leak\" \"1\") \"nope\"")
                   ("src/pages/ok.ss" . "`(p ,(request-path) \" \" ,(request-url))")
                   ("src/pages/c.ss" . "\"c\"")
                   ("src/pages/api.json.ss" . "\"{}\"")
                   ("src/pages/s.ss" . "\"s\"")
                   ("src/pages/t.ss" . "\"t\"")
                   ("src/pages/peek.ss" . "(set-cookie! \"p\" \"1\") \"x\"")
                   ("src/pages/about.ss" . "(define prerender #t) \"about page\"")))]
         [r (build-site root)]
         [p (build-result-project r)]
         [out (build-result-out-dir r)])
    (define (go raw file)
      (let ([route (find (lambda (rt) (string=? (route-file rt) file)) (project-on-demand p))])
        (render-on-demand p route '() (make-request "GET" (substring (decode-url-path raw) 5 (string-length (decode-url-path raw))) raw '() (make-bytevector 0))
                          (rewrite-matcher p out "/docs/"))))
    (define (hdr res name) (let ([h (assoc name (response-headers res))]) (and h (cdr h))))
    (let ([res (go "/docs/missing/?q=1" "missing.ss")])
      (test "rewrite drops the first render's status and cookies" (list (response-status res) (hdr res "Set-Cookie") (hdr res "X-Mw"))
            '(200 #f "1"))
      (test "rewrite under base, query kept" (contains? (response-body res) "<p>/ok/ /docs/ok/?q=1</p>") #t))
    (test "rewritten endpoint typed by its own url" (hdr (go "/docs/c/" "c.ss") "Content-Type") "application/json")
    (test "slash-less rewrite to a built page" (list (response-status (go "/docs/s/" "s.ss"))
                                                     (contains? (utf8->string (response-body (go "/docs/s/" "s.ss"))) "about page"))
          '(200 #t))
    (let ([res (go "/docs/t/" "t.ss")])
      (test "status and type set after next win" (list (response-status res) (hdr res "Content-Type")) '(418 "text/plain")))
    (test "next shows the page's headers" (contains? (response-body (go "/docs/peek/" "peek.ss")) "p=1; Path=/") #t))
  (let* ([root (make-project "mw-order"
                 '(("chezstro.config.ss" . "((output . server))")
                   ("src/middleware.ss" . "
(define (on-request next)
  (set-header! \"Cache-Control\" \"public, max-age=60\")
  (set-header! \"X-Default\" \"mw\")
  (set-status! 203)
  (next))")
                   ("src/pages/private.ss" . "(set-header! \"Cache-Control\" \"no-store\") \"p\"")
                   ("src/pages/plain.ss" . "\"p\"")
                   ("src/pages/go.ss" . "(redirect \"/x/\")")
                   ("src/pages/empty.ss" . "\"\"")))]
         [p (build-result-project (build-site root))])
    (define (go file)
      (let ([route (find (lambda (rt) (string=? (route-file rt) file)) (project-on-demand p))])
        (render-on-demand p route '() (make-request "GET" "/" "/" '() (make-bytevector 0)) #f)))
    (define (hdr res name) (let ([h (assoc name (response-headers res))]) (and h (cdr h))))
    (test "page overrides a default set before next" (hdr (go "private.ss") "Cache-Control") "no-store")
    (test "defaults fill gaps" (map (lambda (r) (list (response-status r) (hdr r "Cache-Control") (hdr r "X-Default"))) (list (go "plain.ss")))
          '((203 "public, max-age=60" "mw")))
    (test "page redirect keeps its status" (response-status (go "go.ss")) 302)
    (test "empty page is still html" (hdr (go "empty.ss") "Content-Type") "text/html; charset=utf-8")
    (test "same status again after next still wins"
          (let* ([root (make-project "mw-status" '(("chezstro.config.ss" . "((output . server))")
                                                   ("src/middleware.ss" . "(define (on-request next) (set-status! 404) (let ([r (next)]) (set-status! 404) r))")
                                                   ("src/pages/go.ss" . "(redirect \"/x/\")")))]
                 [p (build-result-project (build-site root))])
            (response-status (render-on-demand p (car (project-on-demand p)) '() (make-request "GET" "/go/" "/go/" '() (make-bytevector 0)) #f)))
          404))
  (test "rewrite outside base is a 404"
        (response-status ((rewrite-matcher (build-result-project (build-site "tests/.tmp/mw-rw2")) "tests/.tmp/mw-rw2/dist" "/docs/") "/about/"))
        404)
  (test-error "on-request must be defined"
    (build-site (make-project "mw-none" '(("src/middleware.ss" . "(define x 1)") ("src/pages/index.ss" . "\"x\""))))
    "define on-request")
  (test-error "on-request must return a response"
    (build-site (make-project "mw-bad" '(("src/middleware.ss" . "(define (on-request next) \"nope\")") ("src/pages/index.ss" . "\"x\""))))
    "must return a response")
  (test-error "prerendered pages can't redirect"
    (build-site (make-project "mw-redir" '(("src/middleware.ss" . "(define (on-request next) (redirect \"/x/\"))") ("src/pages/index.ss" . "\"x\""))))
    "prerender #f")
  (test-error "no rewrites at build time"
    (build-site (make-project "mw-rw" '(("src/middleware.ss" . "(define (on-request next) (next \"/a/\"))") ("src/pages/index.ss" . "\"x\""))))
    "rewrites only work")
  (test "without middleware, locals default" (let ([root (make-project "mw-off" '(("src/pages/index.ss" . "(local-ref 'x \"d\")")))])
                                               (build-site root)
                                               (read-file-string (path-join root "dist/index.html")))
        "d"))

;; chezstro-pfu.3
(group "sessions"
  (define (site name config)
    (make-project name
      `(("chezstro.config.ss" . ,(string-append "((output . server) " config ")"))
        ("src/pages/count.ss" . "(session-set! 'n (+ 1 (session-get 'n 0))) (number->string (session-get 'n))")
        ("src/pages/peek.ss" . "(format \"~s ~s\" (session-get 'n) (session-id))")
        ("src/pages/login.ss" . "(session-regenerate!) \"ok\"")
        ("src/pages/logout.ss" . "(session-destroy!) \"bye\"")
        ("src/pages/proc.ss" . "(session-set! 'f car) \"x\"")
        ("src/pages/drop.ss" . "(session-delete! 'n) (format \"~s\" (session-keys))"))))
  (define (runner root)
    (let ([p (build-result-project (build-site root))])
      (lambda (file cookie)
        (let ([route (find (lambda (rt) (string=? (route-file rt) file)) (project-on-demand p))])
          (render-on-demand p route '() (make-request "GET" "/" "/" (if cookie (list (cons "cookie" cookie)) '()) (make-bytevector 0)) #f)))))
  (define (set-cookie res)
    (let ([h (assoc "Set-Cookie" (response-headers res))]) (and h (cdr h))))
  (define (cookie-of res)   ; "chezstro_session=<id>"
    (let ([sc (set-cookie res)]) (and sc (substring sc 0 (string-index sc #\;)))))
  (for-each
    (lambda (driver)
      (let* ([root (path-join tmp (string-append "sess-" driver))]
             [go (runner (site (string-append "sess-" driver) (format "(session . ((driver . ~a) (dir . \"store\")))" driver)))]
             [r1 (go "count.ss" #f)]
             [c (cookie-of r1)])
        (define (t name expr expected) (test (string-append driver ": " name) expr expected))
        (t "first visit sets a cookie" (and (set-cookie r1) (contains? (set-cookie r1) "; Path=/; Max-Age=86400; HttpOnly; SameSite=Lax")) #t)
        (t "id is 64 hex" (string-length c) (+ 17 64))
        (t "data survives requests" (response-body (go "count.ss" c)) "2")
        (t "reading saves nothing" (set-cookie (go "peek.ss" c)) #f)
        (t "no session, no cookie" (list (set-cookie (go "peek.ss" #f)) (response-body (go "peek.ss" #f))) '(#f "#f #f"))
        (t "unknown ids start over" (response-body (go "count.ss" "chezstro_session=../../etc/passwd")) "1")
        (let ([r (go "login.ss" c)])
          (t "regenerate: new id" (equal? (cookie-of r) c) #f)
          (t "regenerate: old id dead" (response-body (go "peek.ss" c)) "#f #f")
          (t "regenerate: data moves" (substring (response-body (go "peek.ss" (cookie-of r))) 0 2) "2 ")
          (let ([out (go "logout.ss" (cookie-of r))])
            (t "destroy clears the cookie" (contains? (set-cookie out) "chezstro_session=; Path=/; Max-Age=0") #t)
            (t "destroyed" (response-body (go "peek.ss" (cookie-of r))) "#f #f")))
        (t "delete" (response-body (go "drop.ss" c)) "()")
        (when (string=? driver "fs")
          (t "files under dir" (> (length (filter (lambda (f) (= 64 (string-length f))) (directory-list (path-join root "store")))) 0) #t)
          (test-error "fs: values must read back" (go "proc.ss" #f) "read back equal"))))
    '("memory" "fs"))
  (let ([go (runner (site "sess-opts" "(base . \"/app\") (session . ((cookie . \"sid\") (ttl . 60) (secure . #t)))"))])
    (test "cookie options" (let ([sc (set-cookie (go "count.ss" #f))]) (substring sc (string-index sc #\;) (string-length sc)))
          "; Path=/app; Max-Age=60; HttpOnly; SameSite=Lax; Secure"))
  ;; review fixes
  (let* ([root (site "sess-fix" "(base . \"/app/\") (session . ((driver . fs) (dir . \"store\") (ttl . 60)))")]
         [go (runner root)]
         [c (cookie-of (go "count.ss" #f))]
         [store (path-join root "store")]
         [id (substring c 17 (string-length c))])
    (test "cookie path drops the base's slash" (contains? (set-cookie (go "count.ss" c)) "; Path=/app;") #t)
    (test "store is private" (list (bitwise-and (get-mode store) #o777) (bitwise-and (get-mode (path-join store id)) #o777)) '(#o700 #o600))
    (write-file-string (path-join store id) (format "~s" (cons (+ (time-second (current-time)) 10) '((n . 5)))))
    (test "a read renews a half-expired session" (contains? (or (set-cookie (go "peek.ss" c)) "") "Max-Age=60") #t)
    (test "renewal kept the data" (substring (response-body (go "peek.ss" c)) 0 2) "5 ")
    (write-file-string (path-join root "src/pages/destroy-read.ss") "(session-destroy!) (format \"~s\" (session-get 'n))")
    (let ([go (runner root)] [c (cookie-of (go "count.ss" #f))])
      (let ([r (go "destroy-read.ss" c)])
        (test "destroy then read still clears the cookie" (list (response-body r) (contains? (set-cookie r) "Max-Age=0")) '("#f" #t))))
    (let ([c (cookie-of (go "count.ss" #f))])
      (chmod store #o500)
      (test-error "a failed delete is an error, not a logout" (go "logout.ss" c) "delete")
      (chmod store #o700)))
  (test-error "secure must be boolean" ((runner (site "sess-sec" "(session . ((secure . \"false\")))")) "count.ss" #f) "secure must be #t or #f")
  (test-error "dir not in public" ((runner (site "sess-pub" "(session . ((driver . fs) (dir . \"public/s\")))")) "count.ss" #f) "inside public/")
  (test-error "dir spelled another way" ((runner (site "sess-pub2" "(session . ((driver . fs) (dir . \"./x/../Src/s\")))")) "count.ss" #f) "inside public/")
  (test-error "bad driver" ((runner (site "sess-bad" "(session . ((driver . redis)))")) "count.ss" #f) "memory or fs")
  (test-error "build time" (build-site (make-project "sess-static" '(("src/pages/index.ss" . "(session-get 'x)")))) "only available in pages rendered on demand"))

;; chezstro-pfu.2
(group "actions"
  (test "json round trip" (string->json (json->string '((a . (1 2.5 "x\n")) (b . #t) (c . null)))) '((a 1 2.5 "x\n") (b . #t) (c . null)))
  (test "json escapes" (string->json "\"\\u00e9\\ud83d\\ude00\\/\"") "é😀/")
  (test-error "json trailing" (string->json "{} x") "trailing text")
  (test-error "json depth" (string->json (make-string 500 #\[)) "nested too deeply")
  (let* ([root (make-project "act"
                 '(("chezstro.config.ss" . "((output . server) (base . \"/app\"))")
                   ("src/actions.ss" . "
(define-action 'subscribe
  '((email string (min . 3))
    (count integer optional (default . 1))
    (plan (one-of \"free\" \"pro\") optional)
    (agree boolean))
  (lambda (input)
    (session-set! 'subscribed (alist-ref input 'email))
    `((email . ,(alist-ref input 'email)) (count . ,(alist-ref input 'count)) (agree . ,(alist-ref input 'agree)))))
(define-action 'secret #f
  (lambda (input)
    (unless (local-ref 'user) (action-error 'unauthorized \"log in first\"))
    \"ok\"))
(define-action 'boom #f (lambda (input) (car '())))
(define-action 'proc #f (lambda (input) car))")
                   ("src/middleware.ss" . "(define (on-request next) (when (on-demand?) (local-set! 'user (request-cookie \"user\"))) (next))")
                   ("src/pages/form.ss" . "
(let ([r (action-result 'subscribe)])
  `(p ,(action-url 'subscribe) \" \" ,(action-endpoint 'subscribe) \" \" ,(format \"~s\" r)))")))]
         [r (build-site root)]
         [p (build-result-project r)]
         [out (build-result-out-dir r)])
    (define (call name type body . headers)
      (render-action p name (make-request "POST" (string-append "/_actions/" (symbol->string name)) "/app/_actions/x"
                                          (append (if type (list (cons "content-type" type)) '()) (if (pair? headers) (car headers) '()))
                                          (string->utf8 body))))
    (define (json res) (string->json (response-body res)))
    (define (hdr res name) (let ([h (assoc name (response-headers res))]) (and h (cdr h))))
    (let ([res (call 'subscribe "application/json" "{\"email\":\"ada@x.dev\",\"agree\":true}")])
      (test "json call" (list (response-status res) (hdr res "Content-Type") (json res))
            '(200 "application/json" ((data . ((email . "ada@x.dev") (count . 1) (agree . #t))))))
      (test "actions use sessions" (and (hdr res "Set-Cookie") #t) #t))
    (test "form call coerces" (json (call 'subscribe "application/x-www-form-urlencoded" "email=ada%40x.dev&count=3&agree=on"))
          '((data . ((email . "ada@x.dev") (count . 3) (agree . #t)))))
    (let ([res (call 'subscribe "application/json" "{\"email\":\"a\",\"count\":1.5,\"plan\":\"gold\"}")])
      (test "validation errors" (list (response-status res) (json res))
            '(400 ((error . ((code . "bad-request") (message . "invalid input")
                             (fields . ((email . "must be at least 3 characters") (count . "must be a whole number")
                                        (plan . "must be one of free, pro") (agree . "required")))))))))
    (test "unchecked box is false" (alist-ref (alist-ref (json (call 'subscribe "application/x-www-form-urlencoded" "email=abc")) 'data) 'agree) #f)
    (test "action-error status" (response-status (call 'secret #f "")) 401)
    (test "middleware runs for actions" (json (call 'secret #f "" '(("cookie" . "user=ada")))) '((data . "ok")))
    (test "unknown action" (response-status (call 'nope #f "")) 404)
    (test "bad json" (alist-ref (alist-ref (json (call 'subscribe "application/json" "{nope")) 'error) 'message) "the body is not valid JSON")
    (test "json must be an object" (response-status (call 'subscribe "application/json" "[1]")) 400)
    (test "other bodies refused" (response-status (call 'subscribe "text/plain" "x")) 400)
    (test "handler errors are 500s" (response-status (call 'boom #f "")) 500)
    (test "unserializable result" (response-status (call 'proc #f "")) 500)
    (test "cross-site refused" (response-status (call 'secret #f "" '(("origin" . "https://evil.example") ("host" . "site.example")))) 403)
    (test "same origin ok" (response-status (call 'secret #f "" '(("origin" . "https://site.example") ("host" . "site.example") ("cookie" . "user=a")))) 200)
    (test "fetch metadata" (response-status (call 'secret #f "" '(("sec-fetch-site" . "cross-site")))) 403)
    (test "actions.js under base" (contains? (read-file-string (path-join out "_chezstro/actions.js")) "\"/app/\" + \"_actions/\"") #t)
    (let* ([route (find (lambda (rt) (string=? (route-file rt) "form.ss")) (project-on-demand p))]
           [page (lambda (method raw body)
                   (response-body (render-on-demand p route '()
                                    (make-request method "/form/" raw '(("content-type" . "application/x-www-form-urlencoded")) (string->utf8 body)))))])
      (test "form action result" (contains? (page "POST" "/app/form/?_action=subscribe" "email=ada%40x.dev")
                                            "?_action=subscribe /app/_actions/subscribe ((data (email . \"ada@x.dev\") (count . 1) (agree . #f)))")
            #t)
      (test "no result on GET" (contains? (page "GET" "/app/form/?_action=subscribe" "") " #f</p>") #t)))
  ;; review findings
  (test "json numbers are strict" (map json-number '("1e+21" "-0.5" "01" "#e1e30000000" "+nan.0" "1/3" "#x10" "1e99999" "1e9999"))
        '(1e21 -0.5 #f #f #f #f #f #f #f))
  (let* ([root (make-project "act2"
                 '(("chezstro.config.ss" . "((output . server) (site . \"https://site.example\"))")
                   ("src/actions.ss" . "
(define-action 'nums '((i integer optional) (n number optional (min . 0) (max . 10))) (lambda (in) in))
(define-action 'flags '((agree boolean) (news boolean (default . #t)) (c (one-of 1 2 free) optional)) (lambda (in) in))
(define-action 'where #f (lambda (in) (current-file)))")
                   ("src/pages/index.ss" . "\"x\"")))]
         [p (build-result-project (build-site root))])
    (define (call name type body . headers)
      (render-action p name (make-request "POST" "/_actions/x" "/_actions/x"
                                          (append (if type (list (cons "content-type" type)) '()) (if (pair? headers) (car headers) '()))
                                          (string->utf8 body))))
    (define (form name body . headers) (apply call name "application/x-www-form-urlencoded" body headers))
    (define (json-call name body . headers) (string->json (response-body (apply call name "application/json" body headers))))
    (define (status res) (response-status res))
    (test "no scheme numbers from forms" (map (lambda (b) (status (form 'nums b))) '("i=%23e1e30000000" "n=%2Bnan.0" "i=%23x10" "n=1%2F3" "n=1e9999"))
          '(400 400 400 400 400))
    (test "decimal form numbers" (string->json (response-body (form 'nums "i=-12&n=2.5e0"))) '((data . ((i . -12) (n . 2.5)))))
    (test "json false is a value" (json-call 'flags "{\"agree\":false,\"news\":false}") '((data . ((agree . #f) (news . #f) (c . #f)))))
    (test "empty checkbox value is false" (alist-ref (alist-ref (string->json (response-body (form 'flags "agree="))) 'data) 'agree) #f)
    (test "symbol and number choices from json" (map (lambda (b) (alist-ref (alist-ref (json-call 'flags b) 'data) 'c))
                                                     '("{\"agree\":true,\"c\":\"free\"}" "{\"agree\":true,\"c\":2.0}"))
          '("free" 2))
    (test "behind a proxy" (status (call 'where #f "" '(("origin" . "https://pub.example") ("host" . "127.0.0.1:4321") ("x-forwarded-host" . "pub.example")))) 200)
    (test "configured site" (status (call 'where #f "" '(("origin" . "https://site.example") ("host" . "127.0.0.1:4321")))) 200)
    (test "default port" (status (call 'where #f "" '(("origin" . "http://a.example") ("host" . "a.example:80")))) 200)
    (test "origin checked before the name" (status (call 'nope #f "" '(("origin" . "https://evil.example") ("host" . "a.example")))) 403)
    (test "current-file in an action" (alist-ref (json-call 'where "{}") 'data) (path-join root "src/actions.ss")))
  (test-error "reserved action name"
    (build-site (make-project "act-then" '(("src/actions.ss" . "(define-action 'then #f car)") ("src/pages/index.ss" . "\"x\""))))
    "an action name")
  (test-error "min must be a number"
    (build-site (make-project "act-min" '(("src/actions.ss" . "(define-action 'a '((x string (min . \"1\"))) car)") ("src/pages/index.ss" . "\"x\""))))
    "a field is")
  (test-error "duplicate action"
    (build-site (make-project "act-dup" '(("src/actions.ss" . "(define-action 'a #f car) (define-action 'a #f car)") ("src/pages/index.ss" . "\"x\""))))
    "defined twice")
  (test-error "bad field spec"
    (build-site (make-project "act-spec" '(("src/actions.ss" . "(define-action 'a '((x text)) car)") ("src/pages/index.ss" . "\"x\""))))
    "a field is")
  (test-error "define-action only in actions.ss"
    (build-site (make-project "act-page" '(("src/pages/index.ss" . "(define-action 'a #f car)"))))
    "src/actions.ss")
  (test "no actions, no actions.js"
        (let ([root (make-project "act-none" '(("src/pages/index.ss" . "\"x\"")))]) (build-site root) (file-exists? (path-join root "dist/_chezstro/actions.js")))
        #f))

;; chezstro-pfu.7.1
(group "concurrency"
  (let* ([root (make-project "conc"
                 '(("chezstro.config.ss" . "((output . server))")
                   ("src/middleware.ss" . "(define (on-request next) (local-set! 'who (request-query \"i\")) (next))")
                   ("src/components/Box.ss" . "(define-component (Box) `(i \"box\"))")
                   ("src/pages/mix.ss" . "
(define me (request-query \"i\"))
(define-component (Me) `(b ,me))
(session-set! 'n me)
(sleep (make-time 'time-duration (* 100000 (random 50)) 0))
(let ([ok (and (equal? (local-ref 'who) me) (equal? (session-get 'n) me) (equal? (request-query \"i\") me)
               (equal? (current-url) \"/mix/\"))])
  `(p (Me) (Box) ,(if ok \"ok\" \"MIXED\")))")))]
         [p (build-result-project (build-site root))]
         [route (car (project-on-demand p))]
         [n 40]
         [results (make-vector n #f)]
         [m (make-mutex)] [done (make-condition)] [finished 0])
    (do ([i 0 (+ i 1)]) ((= i n))
      (let ([i i])
        (fork-thread
          (lambda ()
            (let ([r (guard (c [#t (condition->string c)])
                       (response-body (render-on-demand p route '()
                                        (make-request "GET" "/mix/" (format "/mix/?i=~a" i) '() (make-bytevector 0)))))])
              (with-mutex m
                (vector-set! results i r)
                (set! finished (+ finished 1))
                (condition-signal done)))))))
    (with-mutex m (let loop () (when (< finished n) (condition-wait done m) (loop))))
    (test "parallel renders keep their own state"
          (let loop ([i 0] [bad '()])
            (if (= i n)
                (reverse bad)
                (loop (+ i 1) (if (and (string? (vector-ref results i))
                                       (contains? (vector-ref results i) (format "<p><b>~a</b><i>box</i>ok</p>" i)))
                                  bad
                                  (cons (cons i (vector-ref results i)) bad)))))
          '())
    (test "the project's components are untouched"
          (list (hashtable-contains? (project-components p) 'Box) (hashtable-contains? (project-components p) 'Me))
          '(#t #f))))

;; chezstro-2tg.4
(group "dev toolbar"
  (define (page root) (read-file-string (path-join root "dist" "index.html")))
  (test "dev pages get the toolbar with their source file; builds don't"
        (let ([root (make-project "tb-dev" '(("chezstro.config.ss" . "()") ("src/pages/index.ss" . "`(html (head (title \"t\")) (body))")))])
          (build-site root #t)
          (let ([dev (page root)])
            (build-site root #f)
            (list (contains? dev "window.__chezstroDev={\"file\":\"src/pages/index.ss\",\"onDemand\":false")
                  (contains? dev "chezstro-dev-toolbar")
                  (contains? (page root) "__chezstroDev"))))
        '(#t #t #f))
  ;; chezstro-ui2.9
  (test "an integration's toolbar apps: in the page's info, their files served from the entry's folder"
        (let ([root (make-project "tb-apps"
                      '(("chezstro.config.ss" . "((integrations . (\"src/integrations/t.ss\")))")
                        ("src/integrations/t.ss" . "(integration \"t\" 'dev-toolbar-app '((id . \"tok\") (name . \"Tokens\") (icon . \"T\") (entry . \"src/toolbar/tok.js\")) 'dev-toolbar-app '((id . \"two\") (name . \"Two\") (entry . \"src/toolbar/two.mjs\")))")
                        ("src/toolbar/tok.js" . "export default { init() {} };")
                        ("src/toolbar/lib/x.js" . "export const x = 1;")
                        ("src/toolbar/two.mjs" . "export default { init() {} };")
                        ("src/pages/index.ss" . "`(html (head (title \"t\")) (body))")))])
          (build-site root #t)
          (list (contains? (page root) "\"apps\":[{\"id\":\"tok\",\"name\":\"Tokens\",\"icon\":\"T\",\"file\":\"tok.js\"},{\"id\":\"two\",\"name\":\"Two\",\"icon\":\"\",\"file\":\"two.mjs\"}]")
                (car (toolbar-module root "/__chezstro/toolbar/tok/tok.js"))
                (car (toolbar-module root "/__chezstro/toolbar/tok/lib/x.js?v=1"))
                (car (toolbar-module root "/__chezstro/toolbar/tok/../../chezstro.config.ss"))
                (car (toolbar-module root "/__chezstro/toolbar/tok/%2e%2e/%2e%2e/chezstro.config.ss"))
                (car (toolbar-module root "/__chezstro/toolbar/nope/tok.js"))
                (car (toolbar-module root "/__chezstro/toolbar/tok/missing.js"))))
        '(#t 200 200 404 404 404 404))
  (test "a toolbar app's folder serves only module files: no dotfiles, sources or links"
        (let ([root (make-project "tb-apps2"
                      '(("chezstro.config.ss" . "((integrations . (\"src/integrations/t.ss\")))")
                        ("src/integrations/t.ss" . "(integration \"t\" 'dev-toolbar-app '((id . \"tok\") (name . \"Tokens\") (entry . \"src/toolbar/tok.js\")))")
                        ("src/toolbar/tok.js" . "export default { init() {} };")
                        ("src/toolbar/.env" . "SECRET=1")
                        ("src/toolbar/x.ss" . "(x)")
                        ("src/toolbar/s.css" . "b{}")
                        ("secret.js" . "1")
                        ("src/pages/index.ss" . "`(html (head (title \"t\")) (body))")))])
          (system (format "ln -sf ~a ~a" (path-join root "secret.js") (path-join root "src" "toolbar" "link.js")))
          (build-site root #t)
          (map (lambda (u) (car (toolbar-module root (string-append "/__chezstro/toolbar/tok/" u))))
               '("s.css" ".env" "x.ss" "link.js" "tok.js%00.html")))
        '(200 404 404 404 404))
  (test-error "a toolbar app's entry sits in a folder of the project"
              (integration "t" 'dev-toolbar-app '((id . "x") (name . "n") (entry . "app.js")))
              "give a path in a folder of the project")
  (test-error "nor outside it"
              (integration "t" 'dev-toolbar-app '((id . "x") (name . "n") (entry . "../x/app.js")))
              "give a path in a folder of the project")
  (test-error "a toolbar app needs an id, a name and a .js entry"
              (integration "t" 'dev-toolbar-app '((id . "x") (entry . "a.js")))
              "dev-toolbar-app needs name")
  (test-error "a toolbar app's id is lowercase"
              (integration "t" 'dev-toolbar-app '((id . "X y") (name . "n") (entry . "a.js")))
              "use lowercase letters")
  (test-error "a toolbar app's entry is JavaScript"
              (integration "t" 'dev-toolbar-app '((id . "x") (name . "n") (entry . "a.ts")))
              "must be a .js or .mjs file")
  (test "(dev-toolbar . #f) turns it off"
        (let ([root (make-project "tb-off" '(("chezstro.config.ss" . "((dev-toolbar . #f))") ("src/pages/index.ss" . "`(html (head (title \"t\")) (body))")))])
          (build-site root #t)
          (list (contains? (page root) "__chezstroDev") (contains? (page root) "build-id")))
        '(#f #t))
  (test "the page info can't close the script"
        (let ([root (make-project "tb-esc" '(("chezstro.config.ss" . "((base . \"/a</script>b/\"))") ("src/pages/index.ss" . "`(html (head (title \"t\")) (body))")))])
          (build-site root #t)
          (let ([html (page root)])
            (list (contains? html "/a\\u003c/script") (contains? html "/a</script>b/"))))
        '(#t #f)))

;; chezstro-2tg.6
(group "markdoc"
  (define (mdoc text . opts)
    (parameterize ([markdoc-enabled? #t]
                   [markdoc-tags (if (pair? opts) (car opts) '((callout . Callout)))]
                   [markdoc-variables '((version . "1.2") (site . ((name . "S"))))]
                   [markdown-frontmatter '((title . "Doc") (draft . #f) (n . 3))])
      (markdown->sxml text)))
  (test "block tag with markdown inside, attributes, classes"
        (mdoc "{% callout type=\"tip\" .a .b #x %}\nSome **bold**.\n{% /callout %}")
        '((Callout (@ (class "a b") (type "tip") (id "x")) (p "Some " (strong "bold") "."))))
  (test "self-closing, capitalized component, values"
        (mdoc "{% Badge level=2 on=true off=false gone=null list=[1, 2] /%}")
        '((Badge (@ (level "2") (on "true") (off "false") (list (1 2))))))
  (test "variables: frontmatter, config, nested, missing"
        (mdoc "{% $frontmatter.title %} {% $version %} {% $site.name %} [{% $nope %}]")
        '((p "Doc" " " "1.2" " " "S" " [" "]")))
  (test "if/else as blocks, nested ifs, functions"
        (mdoc "{% if $frontmatter.draft %}\ndraft\n{% else /%}\n{% if equals($frontmatter.n, 3) %}\nthree\n{% /if %}\n{% /if %}\n\n{% if and(not($frontmatter.draft), default($nope, true)) %}\nyes\n{% /if %}")
        '((p "three") (p "yes")))
  (test "inline tags and inline if"
        (mdoc "Press {% kbd %}C{% /kbd %}, {% if $frontmatter.draft %}draft{% else /%}live{% /if %}." '((kbd . kbd)))
        '((p "Press " (kbd "C") ", " "live" ".")))
  (test "annotations on headings and paragraphs"
        (mdoc "# Title {% #top .big %}\n\nText {% .lead %}")
        '((h1 (@ (class "big") (id "top")) "Title") (p (@ (class "lead")) "Text")))
  (test "tags in code stay text"
        (mdoc "`{% x %}`")
        '((p (code "{% x %}"))))
  (test "a nested tag of the same name"
        (mdoc "{% callout %}\n{% callout %}\nin\n{% /callout %}\n{% /callout %}")
        '((Callout (Callout (p "in")))))
  (test-error "unknown lowercase tag" (mdoc "{% calout /%}") "map it to a component")
  (test-error "unclosed tag" (mdoc "{% callout %}\nx") "never closed")
  (test-error "stray close" (mdoc "{% /callout %}") "closes nothing")
  (test-error "bare word value" (mdoc "{% callout type=tip /%}") "write strings in quotes")
  (test-error "unknown function" (mdoc "{% if nope(1) %}\nx\n{% /if %}") "unknown function")
  (test "truthiness and default() follow Markdoc"
        (parameterize ([markdoc-enabled? #t] [markdoc-variables '((zero . 0) (empty . "") (off . #f))] [markdown-frontmatter '()])
          (markdown->sxml "{% if $zero %}z{% /if %}{% if $empty %}e{% /if %}{% if $nope %}n{% /if %}{% if default($off, true) %}d{% /if %}{% if default($nope, true) %}u{% /if %}"))
        '((p "z" "e" "u")))
  (test "else-if chains, block and inline"
        (list (mdoc "{% if $frontmatter.draft %}\nA\n{% else equals($frontmatter.n, 3) /%}\nB\n{% else /%}\nC\n{% /if %}")
              (mdoc "{% if $frontmatter.draft %}A{% else $frontmatter.draft /%}B{% /if %}")
              (mdoc "{% if $frontmatter.draft %}A{% else $frontmatter.draft /%}B{% else /%}C{% /if %}"))
        '(((p "B")) ((p)) ((p "C"))))
  (test "an else in code isn't the if's"
        (list (mdoc "{% if $frontmatter.draft %}\n```\n{% else /%}\n```\n{% else /%}\nE\n{% /if %}")
              (mdoc "{% if $frontmatter.title %}`{% else /%}`{% /if %}"))
        '(((p "E")) ((p (code "{% else /%}")))))
  (test "annotations with values; an annotated id is taken"
        (list (mdoc "Text {% width=\"25%\" .x %}") (mdoc "# A {% #b %}\n\n# B"))
        '(((p (@ (class "x") (width "25%")) "Text")) ((h1 (@ (id "b")) "A") (h1 (@ (id "b-1")) "B"))))
  (test "a stray {% inside an inline tag is text"
        (mdoc "{% kbd %}x {% y{% /kbd %}" '((kbd . kbd)))
        '((p (kbd "x {% y"))))
  (test "plain markdown ignores {% %}"
        (markdown->sxml "a {% b %}")
        '((p "a {% b %}")))
  (test ".mdoc pages and entries render with the config's tags and variables"
        (let ([root (make-project "mdoc-site"
                      '(("chezstro.config.ss" . "((markdoc . ((tags . ((callout . Callout))) (variables . ((v . \"2\"))))))")
                        ("src/components/Callout.ss" . "(define-component (Callout [type \"note\"]) `(aside (@ (class ,type)) (slot)))")
                        ("src/pages/intro.mdoc" . "---\ntitle: Hi\n---\n# {% $frontmatter.title %} v{% $v %}\n\n{% callout type=\"tip\" %}\nx\n{% /callout %}\n")
                        ("src/content/g/one.mdoc" . "---\ntitle: G\n---\n{% callout %}\ny\n{% /callout %}\n")
                        ("src/pages/index.ss" . "`(html (body ,@(render-entry (get-entry 'g \"one\"))))")))])
          (build-site root)
          (list (contains? (read-file-string (path-join root "dist/intro/index.html")) "<h1 id=\"hi-v2\">Hi v2</h1><aside class=\"tip\"><p>x</p></aside>")
                (contains? (read-file-string (path-join root "dist/index.html")) "<aside class=\"note\"><p>y</p></aside>")))
        '(#t #t))
  ;; chezstro-ui2.13
  (test "a partial, relative to its file, with its own variables and the page's"
        (let ([root (make-project "mdoc-partial" '(("chezstro.config.ss" . "((markdoc . ((variables . ((site . \"S\"))))))")
                                                   ("src/pages/a.mdoc" . "{% partial file=\"_p/hi.mdoc\" variables={who: \"you\", \"n-x\": [1, 2]} /%}\n")
                                                   ("src/pages/_p/hi.mdoc" . "Hi {% $who %} at {% $site %}\n\n{% partial file=\"_in.mdoc\" /%}\n")
                                                   ("src/pages/_p/_in.mdoc" . "*in*\n")))])
          (build-site root)
          (contains? (read-file-string (path-join root "dist/a/index.html")) "<p>Hi you at S</p><p><em>in</em></p>"))
        #t)
  (test-error "a partial that includes itself"
        (let ([root (make-project "mdoc-loop" '(("src/pages/a.mdoc" . "{% partial file=\"_l.mdoc\" /%}\n")
                                                ("src/pages/_l.mdoc" . "{% partial file=\"_l.mdoc\" /%}\n")))])
          (build-site root))
        "partial _l.mdoc includes itself")
  (test-error "a missing partial"
        (let ([root (make-project "mdoc-nopart" '(("src/pages/a.mdoc" . "{% partial file=\"_x.mdoc\" /%}\n")))])
          (build-site root))
        "partial _x.mdoc: no file")
  (test "a table: the first row is the head, cells hold Markdown, annotations apply"
        (parameterize ([markdoc-enabled? #t])
          (markdown->sxml "{% table .t %}\n* A\n* **B**\n---\n* 1\n* `2`\n---\n* 3\n* 4\n{% /table %}\n"))
        '((table (@ (class "t")) (thead (tr (th "A") (th (strong "B"))))
                 (tbody (tr (td "1") (td (code "2"))) (tr (td "3") (td "4"))))))
  (test "a --- in a code block inside a cell doesn't split the row"
        (let ([html (sxml->html (parameterize ([markdoc-enabled? #t])
                                  (markdown->sxml "{% table %}\n* A\n---\n* x\n\n  ```\n  ---\n  ```\n{% /table %}\n")))])
          (list (length (filter (lambda (i) (string-prefix? "<tr>" (substring html i (string-length html))))
                                (iota (string-length html))))
                (contains? html "<span class=\"line\">---</span>")))
        '(2 #t))
  (test-error "a partial that includes itself through ./ or .."
        (let ([root (make-project "mdoc-loop2" '(("src/pages/a.mdoc" . "{% partial file=\"sub/_a.mdoc\" /%}\n")
                                                 ("src/pages/sub/_a.mdoc" . "{% partial file=\"../sub/./_a.mdoc\" /%}\n")))])
          (build-site root))
        "includes itself")
  (test "a partial: frontmatter dropped, its own link definitions, / from the root, errors name it"
        (let ([root (make-project "mdoc-part2" '(("src/pages/a.mdoc" . "[d]\n\n{% partial file=\"/src/_p/x.mdoc\" /%}\n\nafter [d]\n")
                                                 ("src/_p/x.mdoc" . "---\ntitle: X\n---\nin [d]\n\n[d]: /p\n")
                                                 ("src/pages/b.mdoc" . "{% partial file=\"../_p/bad.mdoc\" /%}\n")
                                                 ("src/_p/bad.mdoc" . "{% nosuch %}\nx\n{% /nosuch %}\n")))])
          (list (guard (e [#t (contains? (condition-message e) "in partial tests/.tmp/mdoc-part2/src/_p/bad.mdoc: unknown tag {% nosuch %}")]) (build-site root) #f)
                (begin (delete-file (path-join root "src/pages/b.mdoc")) (build-site root)
                       (let ([h (read-file-string (path-join root "dist/a/index.html"))])
                         (list (contains? h "<p>[d]</p><p>in <a href=\"/p\">d</a></p><p>after [d]</p>") (contains? h "title: X"))))))
        '(#t (#t #f)))
  (test "table rows: breaks inside a cell, ***, conditional rows, an empty head"
        (parameterize ([markdoc-enabled? #t] [markdoc-variables '((x . #t) (y . #f))])
          (map (lambda (s) (sxml->html (markdown->sxml s)))
               '("{% table %}\n* A\n---\n* a\n\n  ---\n\n  after\n{% /table %}\n"
                 "{% table %}\n* H\n***\n* a\n{% if $x %}\n---\n* b\n{% /if %}\n{% if $y %}\n---\n* c\n{% /if %}\n{% /table %}\n"
                 "{% table %}\n---\n* a\n{% /table %}\n")))
        '("<table><thead><tr><th>A</th></tr></thead><tbody><tr><td><p>a</p><hr><p>after</p></td></tr></tbody></table>"
          "<table><thead><tr><th>H</th></tr></thead><tbody><tr><td>a</td></tr><tr><td>b</td></tr></tbody></table>"
          "<table><thead></thead><tbody><tr><td>a</td></tr></tbody></table>"))
  (test-error "a table row that isn't a list"
        (parameterize ([markdoc-enabled? #t]) (markdown->sxml "{% table %}\nplain\n{% /table %}\n"))
        "each row is a list")
  (test-error "a bad tags table is an error"
        (let ([root (make-project "mdoc-bad" '(("chezstro.config.ss" . "((markdoc . ((tags . ((callout . \"Callout\"))))))") ("src/pages/a.mdoc" . "x")))])
          (build-site root))
        "maps to a component name"))

;; chezstro-2tg.2
(group "hot css"
  (test "only .css changed"
        (map (lambda (pair) (css-only-change? (car pair) (cdr pair) "/p/src/islands"))
             '(((("a.css" . 1) ("p.ss" . 1)) . (("a.css" . 2) ("p.ss" . 1)))
               ((("a.css" . 1) ("p.ss" . 1)) . (("a.css" . 2) ("p.ss" . 2)))
               ((("a.css" . 1)) . (("a.css" . 1) ("b.CSS" . 5)))
               ((("a.css" . 1) ("p.ss" . 1)) . (("a.css" . 1)))
               ((("a.css" . 1)) . (("a.css" . 1)))
               ((("/p/src/islands/w.css" . 1)) . (("/p/src/islands/w.css" . 2)))))
        '(#t #f #t #f #f #f))
  (test "the dev script swaps stylesheets on a CSS-only build"
        (list (contains? livereload-js "hotCss") (contains? livereload-js "location.reload()"))
        '(#t #t)))

;; chezstro-2tg.1
(group "framework ssr"
  ;; a fake node: renders <b>framework:props</b>, fails for Boom, logs to stderr
  (define fake-node (path-join tmp "fake-node"))
  (define fake-ready
    (begin
      (write-file-string fake-node
        (string-append "#!/bin/sh\necho started >&2\nwhile IFS= read -r line; do\n"
                       "  id=$(printf '%s' \"$line\" | sed 's/^{\"id\":\\([0-9]*\\).*/\\1/')\n"
                       "  case \"$line\" in *Boom*) printf '\\001chz {\"id\":%s,\"error\":\"Error: kaboom\"}\\n' \"$id\";; *)\n"
                       "  fw=$(printf '%s' \"$line\" | sed 's/.*\"framework\":\"\\([a-z]*\\)\".*/\\1/')\n"
                       "  props=$(printf '%s' \"$line\" | sed 's/.*\"props\":\\(.*\\)}$/\\1/' | sed 's/\"/\\\\\"/g')\n"
                       "  printf 'stray output, no newline'\n"
                       "  printf '\\001chz {\"id\":%s,\"html\":\"<b>%s:%s</b>\"}\\n' \"$id\" \"$fw\" \"$props\";; esac\ndone\n"))
      (chmod fake-node #o755)
      (putenv "CHEZSTRO_NODE" fake-node)
      #t))
  (define (site name page)
    (let ([root (make-project name `(("src/islands/C.js" . "export default () => null;")
                                     ("src/islands/Boom.js" . "export default () => null;")
                                     ("src/pages/index.ss" . ,page)))])
      (build-site root)
      (read-file-string (path-join root "dist/index.html"))))
  ;; chezstro-ui2.14
  (test "React islands get a useId prefix each, unique on the page"
        (let ([html (site "ssr-prefix" "`(div (island (@ (component \"C\") (framework \"react\") (client \"load\")))
                                              (island (@ (component \"C\") (framework \"vue\") (client \"load\")))
                                              (island (@ (component \"C\") (framework \"react\") (client \"only\"))))")])
          (list (let loop ([from 0] [acc '()])
                  (let ([i (string-contains html "prefix=\"r" from)])
                    (if i
                        (loop (+ i 1) (cons (substring html (+ i 8) (string-contains html "\"" (+ i 8))) acc))
                        (and (= (length acc) 2) (not (string=? (car acc) (cadr acc)))
                             (for-all (lambda (p) (string-suffix? "-" p)) acc)))))
                (contains? html "ssr=\"\" prefix=\"r")
                (contains? html "framework=\"vue\" ssr=\"\" props")))
        '(#t #t #t))
  ;; chezstro-ui2.7
  (test-error "a render past (node-timeout . n) is stopped"
              (let ([root (make-project "ssr-slow" `(("src/islands/Slow.js" . "export default () => null;")
                                                     ("chezstro.config.ss" . "((node-timeout . 0.5))")
                                                     ("src/pages/index.ss" . "`(p (island (@ (component \"Slow\") (framework \"react\"))))")))]
                    [slow (path-join tmp "slow-node")])
                (write-file-string slow "#!/bin/sh\nwhile IFS= read -r line; do sh -c 'sleep 30; true'; done\n")   ; a grandchild
                (chmod slow #o755)
                (dynamic-wind (lambda () (putenv "CHEZSTRO_NODE" slow))
                              (lambda () (build-site root))
                              (lambda () (putenv "CHEZSTRO_NODE" fake-node))))
              "took longer than 0.5 seconds in Node, so it was stopped. If it needs longer, raise (node-timeout . 1.0)")
  (test "after a timeout the next render starts a fresh Node"
        (contains? (site "ssr-after-slow" "`(p (island (@ (component \"C\") (framework \"react\"))))") "<b>react:{}</b>")
        #t)
  ;; chezstro-u4o
  (test "an island on an MDX page loads the islands runtime"
        (let ([root (make-project "ssr-mdx" '(("src/islands/C.js" . "export default () => null;")
                                              ("src/pages/m.mdx" . "# Hi\n\n{(island (@ (component \"C\") (framework \"react\") (client \"load\")))}\n")))])
          (build-site root)
          (let ([h (read-file-string (path-join root "dist/m/index.html"))])
            (list (contains? h "<chez-island") (contains? h "_chezstro/islands.js"))))
        '(#t #t))
  (test "a hydrated island carries the server HTML and the ssr attribute"
        (let ([html (site "ssr-load" "`(p (island (@ (component \"C\") (framework \"vue\") (client \"visible\") (props ((n . 2))))))")])
          (list (contains? html "framework=\"vue\" ssr=\"\"") (contains? html "<b>vue:{\"n\":2}</b></chez-island>")))
        '(#t #t))
  (test "no client: static HTML, no island, no runtime"
        (let ([html (site "ssr-static" "`(html (head (title \"t\")) (body (island (@ (component \"C\") (framework \"react\")))))")])
          (list (contains? html "<b>react:{}</b>") (contains? html "chez-island") (contains? html "islands.js")))
        '(#t #f #f))
  (test "client only shows its children until it mounts"
        (contains? (site "ssr-only-kids" "`(p (island (@ (component \"C\") (framework \"react\") (client \"only\")) (i \"loading\")))") "<i>loading</i></chez-island>")
        #t)
  (test "client only: no server render"
        (let ([html (site "ssr-only" "`(p (island (@ (component \"C\") (framework \"react\") (client \"only\"))))")])
          (list (contains? html "<b>") (contains? html "ssr=")))
        '(#f #f))
  (test-error "a render error names the island" (site "ssr-boom" "`(p (island (@ (component \"Boom\") (framework \"preact\") (client \"load\"))))") "island Boom (preact) failed to render on the server")
  (test-error "a precompiled svelte island needs client only" (site "ssr-svelte" "`(p (island (@ (component \"C\") (framework \"svelte\") (client \"load\"))))") "give a precompiled one (client \"only\")")   ; chezstro-ui2.5
  (test-error "a missing island file" (site "ssr-missing" "`(p (island (@ (component \"Nope\") (framework \"react\") (client \"load\"))))") "island Nope: no")
  (test-error "no node"
              (dynamic-wind (lambda () (putenv "CHEZSTRO_NODE" "/nonexistent/node"))
                            (lambda () (site "ssr-nonode" "`(p (island (@ (component \"C\") (framework \"react\") (client \"load\"))))"))
                            (lambda () (putenv "CHEZSTRO_NODE" fake-node)))
              "render on the server with Node.js")
  (test "the adapters hydrate server HTML"
        (map (lambda (f) (contains? (cdr (assoc f framework-adapters)) "hasAttribute('ssr')")) '("react" "preact" "vue"))
        '(#t #t #t))
  (putenv "CHEZSTRO_NODE" ""))

;; chezstro-ui2.1
(group "stylesheets"
  ;; a fake node: answers /*node:<file name>*/, fails for bad.scss
  (define css-node (path-join tmp "fake-css-node"))
  (define css-node-ready
    (begin
      (write-file-string css-node
        (string-append "#!/bin/sh\nwhile IFS= read -r line; do\n"
                       "  id=$(printf '%s' \"$line\" | sed 's/^{\"id\":\\([0-9]*\\).*/\\1/')\n"
                       "  f=$(printf '%s' \"$line\" | sed 's/.*\"file\":\"[^\"]*\\/\\([^\"/]*\\)\".*/\\1/')\n"
                       "  case \"$f\" in bad.scss) printf '\\001chz {\"id\":%s,\"error\":\"Error: Undefined variable.\"}\\n' \"$id\";;\n"
                       "  *) printf '\\001chz {\"id\":%s,\"css\":\"/*!node:%s*/\"}\\n' \"$id\" \"$f\";; esac\ndone\n"))
      (chmod css-node #o755)
      (putenv "CHEZSTRO_NODE" css-node)
      #t))
  (define (site name files page)
    (let ([root (make-project name (cons (cons "src/pages/index.ss" page) files))])
      (build-site root)
      root))
  (define (index root) (read-file-string (path-join root "dist/index.html")))
  (define (linked root name)
    (let* ([html (index root)]
           [i (string-contains html (string-append "/_assets/css/" name "."))]
           [j (and i (string-contains html "\"" i))])
      (and j (read-file-string (path-join root "dist" (substring html (+ i 1) j))))))
  (test "plain CSS is linked under a hashed name, as written, with other attributes"
        (let ([root (site "css-plain" '(("src/styles/g.css" . "a{color:red}"))
                          "`(html (head (Stylesheet (@ (src \"g.css\") (media \"print\")))) (body))")])
          (list (and (string-contains (index root) "<link rel=\"stylesheet\" href=\"/_assets/css/g.") (string-contains (index root) ".css\" media=\"print\">") #t)
                (linked root "g")))
        '(#t "a{color:red}"))
  (test "Sass goes through Node"
        (linked (site "css-sass" '(("src/styles/s.scss" . "$a: 1px; p{margin:$a}"))
                      "`(html (head (Stylesheet (@ (src \"s.scss\")))) (body))")
                "s")
        "/*!node:s.scss*/")
  (test "which sheets need Node"
        (let ([root (make-project "css-needs" '(("src/styles/a.css" . "")))])
          (list (needs-node? root "a.css" "a{}")
                (needs-node? root "a.css" "@import \"tailwindcss\";")
                (needs-node? root "a.css" "@import 'tailwindcss' source(none);")
                (needs-node? root "b.SCSS" "")
                (begin (write-file-string (path-join root "postcss.config.mjs") "export default {}")
                       (needs-node? root "a.css" "a{}"))))
        '(#f #t #t #t #t))
  (test "every sheet but partials is processed and listed for the server"
        (let ([root (site "css-all" '(("src/styles/used.css" . "u{}") ("src/styles/sub/unused.css" . "x{}")
                                      ("src/styles/_part.scss" . "p{}") ("src/styles/.hidden.css" . "h{}"))
                          "`(html (head (Stylesheet (@ (src \"used.css\")))) (body))")])
          (parameterize ([current-root root])
            (list (stylesheet-sources)
                  (map car (call-with-input-file (stylesheet-manifest-file) read))
                  (length (directory-list (path-join root "dist/_assets/css"))))))
        '(("sub/unused.css" "used.css") ("sub/unused.css" "used.css") 2))
  (test "stylesheet-url gives the same URL"
        (let ([root (site "css-url" '(("src/styles/g.css" . "a{}"))
                          "`(html (head (link (@ (rel \"stylesheet\") (href ,(stylesheet-url \"g.css\"))))) (body (Stylesheet (@ (src \"/g.css\")))))")])
          (let* ([html (index root)] [i (string-contains html "/_assets")])
            (and i (string-contains html (substring html i (+ i 28)) (+ i 28)) #t)))
        #t)
  (test-error "a processing error names the sheet"
              (site "css-bad" '(("src/styles/bad.scss" . "x")) "`(html (head (Stylesheet (@ (src \"bad.scss\")))) (body))")
              "bad.scss failed to process")
  (test-error "a missing sheet points at public/"
              (site "css-public" '(("public/old.css" . "x{}")) "`(html (head (Stylesheet (@ (src \"old.css\")))) (body))")
              "no src/styles/old.css (public/old.css is served as written")
  (test-error "src stays inside src/styles"
              (site "css-dots" '() "`(html (head (Stylesheet (@ (src \"../x.css\")))) (body))")
              "must name a file in src/styles/")
  (test-error "no node names the sheet"
              (dynamic-wind (lambda () (putenv "CHEZSTRO_NODE" "/nonexistent/node"))
                            (lambda () (site "css-nonode" '(("src/styles/s.scss" . "")) "`(html (head (Stylesheet (@ (src \"s.scss\")))) (body))"))
                            (lambda () (putenv "CHEZSTRO_NODE" css-node)))
              "src/styles/s.scss is processed (Sass, PostCSS or Tailwind) with Node.js")
  (test "chezstro add tailwind writes the sheet once, or puts the import first"
        (let ([root (make-project "css-add" '(("src/pages/index.ss" . "1")))])
          (let*-values ([(d1 k1 a1) (add-integration root "tailwind")]
                        [(d2 k2 a2) (add-integration root "tailwind")])
            (let ([first (read-file-string (path-join root "src/styles/global.css"))])
              (write-file-string (path-join root "src/styles/global.css") "b{}\n")
              (let-values ([(d3 k3 a3) (add-integration root "tailwind")])
                (list k1 a1 a2 first a3 (read-file-string (path-join root "src/styles/global.css")))))))
        '(file ("src/styles/global.css") () "@import \"tailwindcss\";\n" ("src/styles/global.css") "@import \"tailwindcss\";\nb{}\n"))
  (test "src is normalized: ./g.css and g.css are one sheet"
        (let* ([root (site "css-norm" '(("src/styles/g.css" . "a{}"))
                           "`(html (head (Stylesheet (@ (src \"./g.css\"))) (Stylesheet (@ (src \"g.css\")))) (body))")]
               [html (index root)]
               [i (string-contains html "/_assets/css/g.")]
               [url (substring html i (string-contains html "\"" i))])
          (list (and (string-contains html url (+ i 1)) #t)
                (equal? (cdr (assoc "g.css" (parameterize ([current-root root]) (call-with-input-file (stylesheet-manifest-file) read)))) url)))
        '(#t #t))
  (test-error "a partial isn't linked on its own"
              (site "css-partial" '(("src/styles/_p.scss" . "")) "`(html (head (Stylesheet (@ (src \"_p.scss\")))) (body))")
              "_p.scss is a partial or a hidden file")
  (test "output names are safe in a URL"
        (let ([html (index (site "css-hash" '(("src/styles/a#b c.css" . "a{}")) "`(html (head (Stylesheet (@ (src \"a#b c.css\")))) (body))"))])
          (and (string-contains html "/_assets/css/a-b-c.") #t))
        #t)
  (test "Tailwind imports, however written"
        (map tailwind-import? '("@import \"tailwindcss\";" "@import  'tailwindcss';" "@import\n\"tailwindcss\";" "@import\"tailwindcss\";"
                                "@import url( \"tailwindcss\" );" "@import \"tailwindcss/utilities\";" "@tailwind base;"
                                "@import \"tailwindcss-animate\";" "@import \"other.css\";" "a{}"))
        '(#t #t #t #t #f #t #t #f #f #f))
  (test "add tailwind wants Tailwind 4's import, outside comments"
        (map tailwind-v4-import? '("@import 'tailwindcss';" "@tailwind base;" "/* @import \"tailwindcss\"; */ a{}" "/* x */ @import \"tailwindcss\";"))
        '(#t #f #f #t))
  (test "add tailwind keeps @charset first and knows a single-quoted import"
        (let ([root (make-project "css-add2" '(("src/pages/index.ss" . "1") ("src/styles/global.css" . "@charset \"utf-8\";\nb{}\n")))])
          (let-values ([(d1 k1 a1) (add-integration root "tailwind")])
            (let ([text (read-file-string (path-join root "src/styles/global.css"))])
              (write-file-string (path-join root "src/styles/global.css") "@import 'tailwindcss';\n")
              (let-values ([(d2 k2 a2) (add-integration root "tailwind")])
                (list k1 text a2)))))
        '(file-edit "@charset \"utf-8\";\n@import \"tailwindcss\";\nb{}\n" ()))
  ;; chezstro-ui2.4
  (test "an islands-only change: edits to islands that were and are there"
        (let ([d "/p/src/islands"]
              [base '(("/p/src/islands/A.tsx" . 1) ("/p/src/islands/lib/f.ts" . 1) ("/p/src/pages/index.ss" . 1))])
          (list (islands-only-change? base '(("/p/src/islands/A.tsx" . 2) ("/p/src/islands/lib/f.ts" . 1) ("/p/src/pages/index.ss" . 1)) d)
                (islands-only-change? base '(("/p/src/islands/A.tsx" . 1) ("/p/src/islands/lib/f.ts" . 2) ("/p/src/pages/index.ss" . 1)) d)
                (islands-only-change? base '(("/p/src/islands/A.tsx" . 2) ("/p/src/islands/lib/f.ts" . 1) ("/p/src/pages/index.ss" . 2)) d)
                (islands-only-change? base (cons '("/p/src/islands/B.tsx" . 1) base) d)
                (islands-only-change? (cons '("/p/src/islands/P.js" . 1) base)
                                      '(("/p/src/islands/P.js" . 1) ("/p/src/islands/A.tsx" . 1) ("/p/src/islands/lib/f.ts" . 2) ("/p/src/pages/index.ss" . 1)) d)
                (islands-only-change? base base d)))
        '(#t #t #f #f #f #f))
  ;; chezstro-ui2.4
  (test "CSS under src/islands/, and a plain file another imports, reload the page"
        (let* ([root (make-project "hot-helper" '(("src/islands/P.js" . "import { w } from './util.js';\n")
                                                  ("src/islands/util.js" . "export const w = 1;\n")
                                                  ("src/islands/Q.js" . "export default () => {};\n")
                                                  ("src/islands/s.css" . "b{}")))]
               [d (path-join root "src" "islands")]
               [sig (lambda (n) (map (lambda (f) (cons (path-join d f) (if (string=? f n) 2 1))) '("P.js" "util.js" "Q.js" "s.css")))])
          (list (islands-only-change? (sig "") (sig "s.css") d)
                (islands-only-change? (sig "") (sig "util.js") d)
                (islands-only-change? (sig "") (sig "Q.js") d)))
        '(#f #f #t))
  (test "a Sass change is a CSS-only change"
        (css-only-change? '(("src/styles/a.scss" . 1)) '(("src/styles/a.scss" . 2)) "/p/src/islands")
        #t)
  (putenv "CHEZSTRO_NODE" ""))

;; chezstro-ui2.6
;; chezstro-ui2.8
;; chezstro-ui2.12
(group "container"
  (define root
    (make-project "container"
      '(("src/components/Card.ss" . "(define-component (Card [title \"?\"]) `(div (@ (class \"card\")) (h2 ,title) (slot) (style \"h2 { color: red; }\")))")
        ("src/components/Who.ss" . "(define-component (Who) `(p ,(or (request-query \"name\") \"nobody\")))")
        ("src/pages/index.ss" . "`(html (head (title \"home\")) (body (Card (@ (title \"Home\")) (p \"x\"))))")
        ("src/pages/about.md" . "---\ntitle: About\n---\n# About us\n")
        ("src/pages/p/[id].ss" . "(define (get-static-paths) (list (static-path '((id . \"a\")) '((n . 1))) (static-path '((id . \"b\")) '((n . 2)))))\n`(html (body (p ,(format \"~a=~a\" (param 'id) (prop 'n)))))")
        ("src/pages/hi.ss" . "(define prerender #f)\n(set-header! \"X-Hi\" \"1\")\n`(html (body (Who)))")
        ;; chezstro-ui2.12: a rewrite to a prerendered page, never built
        ("src/pages/rw.ss" . "(define prerender #f)\n`(p \"rw\")")
        ("src/middleware.ss" . "(define (on-request next) (if (and (on-demand?) (string=? (request-path) \"/rw/\")) (next \"/p/b/\") (next)))"))))
  (define c (open-container root))
  (test "a component with props and children; its styles come first"
        (let ([h (render-component c 'Card '((title . "T")) '((p "child")))])
          (list (string-prefix? "<style>" h) (contains? h "<h2") (contains? h ">T</h2>") (contains? h "<p>child</p>")))
        '(#t #t #t #t))
  (test "a component reads the request it's given"
        (list (render-component c 'Who) (render-component c 'Who '() '() "/?name=Ada"))
        '("<p>nobody</p>" "<p>Ada</p>"))
  (test "a page renders as the build writes it"
        (let ([built (begin (build-site root) (read-file-string (path-join root "dist" "index.html")))])
          (list (equal? (render-page-html c "/") built)
                (equal? (render-page-html c "/about/") (read-file-string (path-join root "dist" "about" "index.html")))))
        '(#t #t))
  (test "a prerendered dynamic page gets its static path's props"
        (list (contains? (render-page-html c "/p/a/") "a=1") (contains? (render-page-html c "/p/b/") "b=2"))
        '(#t #t))
  (test "an on-demand page: status, headers, the request"
        (let ([r (render-page c (container-request "/hi/?name=Bo" '(("Accept" . "text/html"))))])
          (list (response-status r) (assoc "X-Hi" (response-headers r)) (contains? (response-body r) "<p>Bo</p>")))
        '(200 ("X-Hi" . "1") #t))
  (test "a rewrite to a prerendered page renders it"
        (contains? (render-page-html c "/rw/") "b=2")
        #t)
  (test-error "an unknown component" (render-component c 'Nope) "no component Nope")
  (test-error "an unknown page" (render-page c "/zzz/") "no page for /zzz/")
  (test-error "a path outside get-static-paths" (render-page c "/p/c/") "no page for /p/c/"))

(group "csp"
  (import (chezstro csp))
  (define (csp name config page)
    (let ([root (make-project name `(("chezstro.config.ss" . ,config) ("src/pages/index.ss" . ,page)))])
      (build-site root)
      (let* ([h (read-file-string (path-join root "dist/index.html"))]
             [i (string-contains h "<meta http-equiv=\"content-security-policy\"")])
        (and i (substring h (+ i 52) (string-contains h "\">" i))))))
  (define page "`(html (head (title \"t\") (style \"a{color:red}\")) (body (script \"console.log(1)\") (script (@ (src \"/x.js\")) \"\")))")
  (test "SHA-256 and base64"
        (map (lambda (s) (base64-encode (sha256 (string->utf8 s)))) '("" "abc"))
        '("47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=" "ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0="))
  (test "(csp . #t): 'self' and the page's inline script and style, by hash; a script with src isn't hashed"
        (csp "csp-on" "((csp . #t))" page)
        (string-append "script-src 'self' " "'sha256-" (base64-encode (sha256 (string->utf8 "console.log(1)"))) "'"
                       "; style-src 'self' 'sha256-" (base64-encode (sha256 (string->utf8 "a{color:red}"))) "'"))
  (test "directives, resources, extra hashes and the import map's origin"
        (csp "csp-opts" "((import-map . ((\"react\" . \"https://esm.sh/react@19\"))) (csp . ((directives . (\"img-src 'self' https://i.example\")) (script-resources . (\"'self'\" \"https://cdn.example\")) (style-hashes . (\"sha256-abc=\")))))"
             "`(html (head (title \"t\")) (body))")
        (string-append "img-src 'self' https://i.example; script-src 'self' https://cdn.example https://esm.sh 'sha256-"
                       (base64-encode (sha256 (string->utf8 "{\"imports\":{\"react\":\"https://esm.sh/react@19\"}}")))
                       "'; style-src 'self' 'sha256-abc='"))
  (test "off by default"
        (csp "csp-off" "()" page)
        #f)
  (test-error "script-src goes in script-resources" (csp "csp-bad" "((csp . ((directives . (\"script-src x\")))))" page)
              "csp: script-src would override chezstro's hashes")
  (test-error "an unknown key" (csp "csp-key" "((csp . ((script . (\"x\")))))" page) "csp: unknown key script")
  (test-error "strict-dynamic isn't supported" (csp "csp-sd" "((csp . ((strict-dynamic . #t))))" page) "csp: strict-dynamic isn't supported")
  (test-error "directive names in any case" (csp "csp-case" "((csp . ((directives . (\"Script-Src-Elem x\")))))" page) "csp: script-src-elem would override")
  (test-error "hashes are checked" (csp "csp-hash" "((csp . ((script-hashes . (\"abc\")))))" page) "csp: \"abc\" in script-hashes isn't a hash")
  (test "the scanner: İ before, CRLF, > in quotes, src after a newline, src in a value, comments"
        (let ([h (lambda (s) (string-append "'sha256-" (base64-encode (sha256 (string->utf8 s))) "'"))]
              [policy (lambda (html) (csp-meta '() html '()))])
          (list (contains? (policy "<p>İstanbul</p><SCRIPT>a=1</SCRIPT>") (h "a=1"))
                (contains? (policy "<script>\r\nb=1;\r\n</script>") (h "\nb=1;\n"))
                (contains? (policy "<script data-x=\"a>b\">c=1</script>") (h "c=1"))
                (contains? (policy "<script\nsrc=\"/x.js\">d=1</script>") (h "d=1"))
                (contains? (policy "<script data-note=\"src\">e=1</script>") (h "e=1"))
                (contains? (policy "<!-- <script>f=1</script> -->") (h "f=1"))))
        '(#t #t #t #f #t #f))
  (test "the policy goes after <meta charset>, in <HEAD> too; with no head, after the doctype"
        (let ([at (lambda (name page)
                    (let* ([root (make-project name `(("chezstro.config.ss" . "((csp . #t))") ("src/pages/index.html" . ,page)))]
                           [_ (build-site root)]
                           [h (read-file-string (path-join root "dist/index.html"))])
                      (substring h 0 (string-contains h "<meta http-equiv"))))])
          (list (at "csp-charset" "<!doctype html><html><head><meta charset=\"utf-8\"><title>t</title></head><body></body></html>")
                (at "csp-upper" "<!doctype html><HTML><HEAD><title>t</title></HEAD><body></body></HTML>")
                (at "csp-nohead" "<!doctype html><title>t</title><p>x")))
        '("<!doctype html><html><head><meta charset=\"utf-8\">" "<!doctype html><HTML><HEAD>" "<!doctype html>"))
  (test "with a policy, transition-name is a hoisted rule, not a style attribute"
        (let* ([root (make-project "csp-vt" '(("chezstro.config.ss" . "((csp . #t))")
                                              ("src/pages/index.ss" . "`(html (head (title \"t\")) (body (h1 (@ (transition-name \"hero\")) \"x\")))")))]
               [_ (build-site root)]
               [h (read-file-string (path-join root "dist/index.html"))])
          (list (contains? h "data-chz-vt=\"hero\"") (contains? h "[data-chz-vt=\"hero\"]{view-transition-name:hero}") (contains? h "style=\"")))
        '(#t #t #f)))

(group "prefetch"
  (define (pf name config page)
    (let ([root (make-project name `(("chezstro.config.ss" . ,config) ("src/pages/index.ss" . ,page)))])
      (build-site root)
      (list (let ([h (read-file-string (path-join root "dist/index.html"))])
              (let ([i (string-contains h "<meta name=\"chezstro-prefetch\"")])
                (and i (substring h i (+ (string-contains h "</script>" i) 9)))))
            (file-exists? (path-join root "dist/_chezstro/prefetch.js")))))
  (define page "`(html (head (title \"t\")) (body (a (@ (href \"/x/\") (data-prefetch \"\")) \"x\")))")
  (test "(prefetch . #t): hover, links opt in"
        (pf "pf-on" "((prefetch . #t))" page)
        '("<meta name=\"chezstro-prefetch\" content=\"hover\"><script type=\"module\" src=\"/_chezstro/prefetch.js\"></script>" #t))
  (test "prefetch-all and a default strategy"
        (car (pf "pf-all" "((prefetch . ((prefetch-all . #t) (default-strategy . viewport))))" page))
        "<meta name=\"chezstro-prefetch\" content=\"viewport all\"><script type=\"module\" src=\"/_chezstro/prefetch.js\"></script>")
  (test "off by default"
        (pf "pf-off" "()" page)
        '(#f #f))
  (test "a page with the client router prefetches through the router"
        (car (pf "pf-router" "((prefetch . #t))" "`(html (head (title \"t\") (ViewTransitions (@ (router #t)))) (body))"))
        #f)
  (test-error "an unknown strategy"
              (pf "pf-bad" "((prefetch . ((default-strategy . \"click\"))))" page)
              "default-strategy must be hover, tap, viewport, load")
  (test-error "an unknown key"
              (pf "pf-key" "((prefetch . ((prefetchAll . #t))))" page)
              "prefetch: unknown key prefetchAll")
  (test "the script: exported prefetch, data-prefetch=false, HTML links only, load after load"
        (map (lambda (s) (and (string-contains prefetch-js s) #t))
             '("export function prefetch(" "v === 'false'" "a instanceof HTMLAnchorElement" "if (!loaded()) return;"
               "!a.contains(e.relatedTarget)" "attributeFilter: ['href', 'data-prefetch']"))
        '(#t #t #t #t #t #t)))

;; chezstro-ui2.2
(group "island modules"
  ;; a fake node: compiles to /*compiled:<file> jsx:<source>*/, fails for
  ;; Bad.tsx, and renders <b>imported:<file></b>
  (define js-node (path-join tmp "fake-js-node"))
  (define js-node-ready
    (begin
      (write-file-string js-node
        (string-append "#!/bin/sh\nwhile IFS= read -r line; do\n"
                       "  id=$(printf '%s' \"$line\" | sed 's/^{\"id\":\\([0-9]*\\).*/\\1/')\n"
                       "  f=$(printf '%s' \"$line\" | sed 's/.*\"file\":\"\\([^\"]*\\)\".*/\\1/' | sed 's/.*\\/\\([^/]*\\/[^/]*\\)$/\\1/')\n"
                       "  case \"$line\" in\n"
                       "  *J.tsx*) printf '\\001chz {\"id\":%s,\"js\":\"import{jsx}from\\\\\"react/jsx-runtime\\\\\";export default 1;\"}\\n' \"$id\";;\n"
                       "  *Bad.tsx*) printf '\\001chz {\"id\":%s,\"error\":\"src/islands/Bad.tsx:1:2: Unexpected\"}\\n' \"$id\";;\n"
                       ;; chezstro-ui2.5
                       "  *Sv.svelte*) printf '\\001chz {\"id\":%s,\"js\":\"import \\\\\"svelte/internal/client\\\\\";export default 1;\",\"css\":\"b{x:y}\",\"styles\":[{\"id\":\"svelte-abc\",\"code\":\"b{x:y}\"}],\"imports\":[\"svelte/internal/client\"]}\\n' \"$id\";;\n"
                       ;; chezstro-qww
                       "  *Rt.tsx*) printf '\\001chz {\"id\":%s,\"js\":\"import{actions}from\\\\\"/b/_chezstro/actions.js\\\\\";export default 1;\",\"imports\":[\"/b/_chezstro/actions.js\"]}\\n' \"$id\";;\n"
                       "  *'\"op\":\"minify-js\"'*) printf '\\001chz {\"id\":%s,\"js\":\"/*min*/\"}\\n' \"$id\";;\n"
                       "  *'\"op\":\"js\"'*) j=$(printf '%s' \"$line\" | sed 's/.*\"jsxImportSource\":\"\\([a-z]*\\)\".*/\\1/')\n"
                       "    printf '\\001chz {\"id\":%s,\"js\":\"/*compiled:%s jsx:%s*/export default 1;\"}\\n' \"$id\" \"$f\" \"$j\";;\n"
                       "  *) printf '\\001chz {\"id\":%s,\"html\":\"<b>imported:%s</b>\"}\\n' \"$id\" \"$f\";; esac\ndone\n"))
      (chmod js-node #o755)
      (putenv "CHEZSTRO_NODE" js-node)
      #t))
  (define (site name files page . config)
    (let ([root (make-project name (append (list (cons "src/pages/index.ss" page))
                                           (if (pair? config) (list (cons "chezstro.config.ss" (car config))) '())
                                           files))])
      (build-site root)
      root))
  (define (out root f) (let ([p (path-join root "dist" f)]) (and (file-exists? p) (read-file-string p))))
  ;; chezstro-ui2.5
  (define sv-page "`(p (island (@ (component \"Sv\") (framework \"svelte\") (client \"load\"))) (island (@ (component \"O\") (framework \"solid\") (client \"load\"))))")
  (define sv-files '(("src/islands/Sv.svelte" . "<p>x</p>") ("src/islands/O.tsx" . "import { createSignal } from 'solid-js';\n")))
  (test "a TypeScript island is served compiled; its helpers are bundled, not copied"
        (let ([root (site "im-ts" '(("src/islands/C.tsx" . "x") ("src/islands/lib/u.ts" . "y") ("src/islands/lib/v.js" . "z"))
                          "`(p (island (@ (component \"C\") (client \"load\"))))")])
          (list (out root "_islands/C.js") (out root "_islands/C.tsx") (out root "_islands/lib/u.ts") (out root "_islands/lib/v.js")))
        '("/*compiled:islands/C.tsx jsx:react*/export default 1;" #f #f "z"))
  (test "the server renders the compiled module"
        (contains? (read-file-string (path-join (site "im-ssr" '(("src/islands/C.jsx" . "x"))
                                                      "`(p (island (@ (component \"C\") (framework \"react\") (client \"load\"))))")
                                                "dist/index.html"))
                   "<b>imported:islands/C.js</b>")
        #t)
;; chezstro-qww
  (test "an island may import chezstro's modules; Node gets server versions of them"
        (let* ([root (site "im-rt" '(("src/islands/Rt.tsx" . "x"))
                          "`(p (island (@ (component \"Rt\") (framework \"react\") (client \"load\"))))"
                          "((base . \"/b/\") (import-map . ((\"react\" . \"u\"))) (env . ((PUBLIC_X string client public (default . \"hi\")))))")]
              [stub (lambda (f) (let ([f (path-join root ".chezstro-cache/ssr/_chezstro" f)]) (and (file-exists? f) (read-file-string f))))])
          (list (and (contains? (out root "index.html") "<b>imported:islands/Rt.js</b>") #t)
                (contains? (stub "env.js") "\"hi\"")
                ;; chezstro-qww: only what the site serves, and its base
                (stub "actions.js") (stub "prefetch.js") (stub ".base")))
        '(#t #t #f #f "/b/"))
  (test "with actions and prefetch, their stand-ins too; an action fails as it's called"
        (let* ([root (site "im-rt2" '(("src/islands/Rt.tsx" . "x") ("src/actions.ss" . ""))
                          "`(p (island (@ (component \"Rt\") (framework \"react\") (client \"load\"))))"
                          "((prefetch . #t) (import-map . ((\"react\" . \"u\"))))")]
               [stub (lambda (f) (let ([f (path-join root ".chezstro-cache/ssr/_chezstro" f)]) (and (file-exists? f) (read-file-string f))))])
          (list (contains? (stub "actions.js") "called while rendering on the server")
                (contains? (stub "actions.js") "async")
                (stub "prefetch.js") (stub "env.js") (stub ".base")))
        '(#t #f "export function prefetch() {}\n" #f "/"))
  (test "esbuild leaves chezstro's modules as imports; Node resolves them while rendering"
        (list (contains? island-ssr-script "name: 'chezstro-runtime'")
              (contains? island-ssr-script ".chezstro-cache/ssr/_chezstro/")
              ;; chezstro-qww: in this thread where Node can; not the entry point
              (contains? island-ssr-script "mod.registerHooks({ resolve: chezstroResolve })")
              (contains? island-ssr-script "a.kind === 'entry-point' ? undefined"))
        '(#t #t #t #t))
  (test "JSX for Preact when the import map has Preact and not React, or as configured"
        (list (out (site "im-preact" '(("src/islands/C.tsx" . "x")) "`(p (island (@ (component \"C\") (client \"load\"))))"
                         "((import-map . ((\"preact\" . \"u\"))))")
                   "_islands/C.js")
              (out (site "im-solid" '(("src/islands/C.tsx" . "x")) "`(p (island (@ (component \"C\") (client \"load\"))))"
                         "((jsx-import-source . \"solid\"))")
                   "_islands/C.js"))
        '("/*compiled:islands/C.tsx jsx:preact*/export default 1;" "/*compiled:islands/C.tsx jsx:solid*/export default 1;"))
  (test-error "a compile error names the island and the place"
              (site "im-bad" '(("src/islands/Bad.tsx" . "x")) "`(p (island (@ (component \"Bad\") (framework \"react\") (client \"load\"))))")
              "island Bad failed to compile:\n    src/islands/Bad.tsx:1:2: Unexpected")
  (test "a declaration file is not an island"
        (out (site "im-dts" '(("src/islands/types.d.ts" . "x") ("src/islands/C.js" . "y")) "`(p (island (@ (component \"C\") (client \"load\"))))")
             "_islands/types.d.js")
        #f)
  (test "Script: TypeScript and importing JavaScript are bundled, plain JavaScript copied"
        (let* ([root (site "sc-basic" '(("src/scripts/main.ts" . "let a: number = 1;") ("src/scripts/imp.js" . "import x from \"y\";")
                                        ("src/scripts/plain.js" . "console.log(1);") ("src/scripts/_part.ts" . "x"))
                           "`(html (head (Script (@ (src \"main.ts\")) ) (Script (@ (src \"imp.js\")) ) (Script (@ (src \"plain.js\") (async #t)))) (body))")]
               [html (out root "index.html")]
               [file (lambda (stem) (let* ([i (string-contains html (string-append "/_assets/js/" stem "."))])
                                      (out root (substring html (+ i 1) (string-contains html "\"" i)))))])
          (list (and (string-contains html "<script type=\"module\" src=\"/_assets/js/main.") #t)
                (and (string-contains html "async") #t)
                (file "main") (file "imp") (file "plain")
                (map car (call-with-input-file (path-join root ".chezstro-cache/scripts.ss") read))))
        '(#t #t "/*compiled:scripts/main.ts jsx:react*/export default 1;" "/*compiled:scripts/imp.js jsx:react*/export default 1;"
          "console.log(1);" ("imp.js" "main.ts" "plain.js")))
  (test "which scripts need esbuild"
        (map (lambda (p) (script-needs-node? (car p) (cdr p)))
             '(("a.ts" . "") ("a.jsx" . "") ("a.js" . "console.log(1)") ("a.js" . "import {x} from 'y'") ("a.js" . "import 'y'")
               ("a.js" . "const m = await import('y')") ("a.js" . "import x from 'y'") ("a.mjs" . "myimport(1); a.import = 2")
               ("a.js" . "export { nanoid } from 'nanoid';") ("a.js" . "export * from './x.js'")
               ("a.js" . "s.setProperty('color', 'red', 'important')") ("a.js" . "// imports nothing\nlet a = 'import(';")
               ("a.js" . "const a = 1; export { a };") ("a.js" . "/* import x from 'y' */ let important = `import ${1}`")))
        '(#t #t #f #t #t #t #t #f #t #t #f #f #f #f))
  (test-error "Script refuses a partial"
              (site "sc-part" '(("src/scripts/_p.ts" . "")) "`(html (head (Script (@ (src \"_p.ts\")))) (body))")
              "_p.ts is a partial or a hidden file: use it from another script (import)")
  (test-error "Script names a script"
              (site "sc-css" '(("src/scripts/a.css" . "")) "`(html (head (Script (@ (src \"a.css\")))) (body))")
              "a script is a .js, .mjs, .ts, .mts, .tsx or .jsx file")
  (test "plain JavaScript is minified when the project has esbuild, and not without it"
        (map (lambda (esbuild? config)
               (let ([root (site (format "im-min-~a-~a" esbuild? (and config #t))
                                 `(("src/islands/C.js" . "export default 1;") ("src/scripts/p.js" . "console.log(1);")
                                   ,@(if esbuild? '(("node_modules/esbuild/package.json" . "{}")) '()))
                                 "`(html (head (Script (@ (src \"p.js\")))) (body (island (@ (component \"C\") (client \"load\")))))"
                                 (or config "()"))])
                 (let* ([html (out root "index.html")] [i (string-contains html "/_assets/js/p.")])
                   (list (out root "_islands/C.js") (out root (substring html (+ i 1) (string-contains html "\"" i)))))))
             '(#t #f #t) '(#f #f "((minify . #f))"))
        '(("/*min*/" "/*min*/") ("export default 1;" "console.log(1);") ("export default 1;" "console.log(1);")))

  (test-error "a compiled island sits in src/islands/ itself"
              (site "im-sub" '(("src/islands/lib/S.tsx" . "x")) "`(p (island (@ (component \"lib/S\") (client \"load\"))))")
              "src/islands/lib/S.js (or .ts, .tsx, .jsx, .ss) does not exist")
  (test-error "JSX needs its runtime in the import map"
              (site "im-jsxrt" '(("src/islands/J.tsx" . "x")) "`(p (island (@ (component \"J\") (client \"load\"))))"
                    "((import-map . ((\"react\" . \"https://esm.sh/react@19\"))))")
              "island J imports react/jsx-runtime, which the import map doesn't have: add (\"react/jsx-runtime\" . \"https://esm.sh/react@19/jsx-runtime\")")
  (test "a deleted island's compiled file goes with the next build"
        (let ([root (site "im-stale" '(("src/islands/Old.tsx" . "x")) "`(p (island (@ (component \"Old\") (client \"load\"))))")])
          (let ([before (file-exists? (path-join root ".chezstro-cache/islands/Old.js"))])
            (delete-file (path-join root "src/islands/Old.tsx"))
            (write-file-string (path-join root "src/pages/index.ss") "`(p \"x\")")
            (build-site root)
            (list before (file-exists? (path-join root ".chezstro-cache/islands/Old.js")))))
        '(#t #f))
  ;; chezstro-ui2.5
  (test-error "a compiled island's imports need the import map"
              (site "im-sv-map" sv-files sv-page)
              "island Sv imports svelte/internal/client, which the import map doesn't have")
  (test "Svelte and Solid islands render from their server builds; Svelte's CSS goes in the head"
        (let* ([root (site "im-sv" sv-files sv-page
                           "((import-map . ((\"svelte\" . \"https://esm.sh/svelte@5\") (\"svelte/\" . \"https://esm.sh/svelte@5/\"))))")]
               [html (out root "index.html")])
          (list (contains? html "<b>imported:islands-ssr/Sv.js</b>") (contains? html "<b>imported:islands-ssr/O.js</b>")
                ;; chezstro-l56: under its id, so hydrating doesn't add it again
                (contains? html "<style id=\"svelte-abc\">b{x:y}</style>") (contains? html "framework=\"svelte\" ssr=\"\" prefix=\"r")
                (and (out root "_islands/Sv.js") #t) (and (out root "_islands/O.js") #t)))
        '(#t #t #t #t #t #t))
;; chezstro-l56
  (test "a server build's styles: ids kept when safe, plain CSS otherwise"
        (map (lambda (r) (ssr-styles r))
             (list '((styles ((id . "svelte-a1") (code . "a{}")) ((id . "x\" y") (code . "b{}")) ((code . "c{}")) ((id . "svelte-e") (code . ""))))
                   '((css . "d{}"))
                   '((css . ""))))
        '((("svelte-a1" . "a{}") "b{}" "c{}") ("d{}") ()))
  (test "Svelte ids hash the file with the CSS; a server island's id'd styles go in the head"
        (list (contains? (read-file-string "lib/chezstro/island-ssr.sls") "hash(relative(b.initialOptions.absWorkingDir || '', a.path)")
              (contains? (with-output-to-string (lambda () (write (server-island-placeholder "X" '() '()))))
                         "querySelectorAll('style[id]')"))
        '(#t #t))
  (test "styles-html: plain CSS together, each id'd entry alone"
        (styles-html '("a{x:y}" ("svelte-b" . "b{x:y}") "c{x:y}"))
        "<style>a{x:y}c{x:y}</style><style id=\"svelte-b\">b{x:y}</style>")
  (test-error "a plain .js Svelte island is browser-only"
              (site "im-sv-js" '(("src/islands/P.js" . "export default 1;"))
                    "`(p (island (@ (component \"P\") (framework \"svelte\") (client \"load\"))))")
              "island P: a Svelte island renders on the server from src/islands/P.svelte")
  (test-error "one source per island"
              (site "im-two" '(("src/islands/C.tsx" . "x") ("src/islands/C.js" . "y")) "`(p (island (@ (component \"C\") (client \"load\"))))")
              "island C has more than one source: C.js, C.tsx; keep one")
  (test-error "a missing island names the extensions"
              (site "im-none" '() "`(p (island (@ (component \"Nope\") (client \"load\"))))")
              "src/islands/Nope.js (or .ts, .tsx, .jsx, .ss) does not exist")
  (putenv "CHEZSTRO_NODE" ""))

;; chezstro-ui2.3
(group "minify"
  (define (styled name config)
    (let ([root (make-project name `(("src/components/C.ss" . "(define-component (C) `(p (style \"p { color : red ; }\") \"x\"))")
                                     ("src/styles/g.css" . "a {\n  color : blue ;\n}\n")
                                     ("src/pages/index.ss" . "`(html (head (Stylesheet (@ (src \"g.css\")))) (body (C)))")
                                     ,@(if config (list (cons "chezstro.config.ss" config)) '())))])
      (build-site root)
      (let* ([html (read-file-string (path-join root "dist/index.html"))]
             [i (string-contains html "/_assets/css/")]
             [sheet (read-file-string (path-join root "dist" (substring html (+ i 1) (string-contains html "\"" i))))])
        (list (and (string-contains html "{color :red}") #t) sheet))))
  (test "whitespace and comments go; strings, url() and notices stay"
        (map minify-css
             '("a :hover , b > c {\n  color : red ;\n  margin: calc(1px + 2px) !important ;\n}\n"
               "/* x */ a{b:c} /*! keep */ @media (min-width: 600px) { a { x: \"  s ; } \" } }"
               "a { background: url( a.png ) no-repeat; content: 'it\\'s' }"
               "a{x:y;}b{}  c{--v: 1 2}"
               "div/**/p{}"
               "a{x:1;;}"))
        '("a :hover,b > c{color :red;margin:calc(1px + 2px)!important}"
          "a{b:c}/*! keep */ @media (min-width:600px){a{x:\"  s ; } \"}}"
          "a{background:url( a.png ) no-repeat;content:'it\\'s'}"
          "a{x:y}b{}c{--v:1 2}"
          "div/**/p{}"
          "a{x:1;}"))
  ;; chezstro-ui2.3
  (test "escapes are text: quotes, ; } : , and hex escapes with their space"
        (map minify-css
             '(".b\\:c-\\[\\'\\'\\]::before { x: ''; } .t::after { content: 'a  b'; }"
               ".a{font-family:x\\;}.b{color:red}"
               ".x\\} .y, .w\\: .z, .e\\, .f {}"
               ".u\\31  .v {}"
               ".p/**/:hover, .q/* c */.r, a /* c */ b {}"
               "@media screen and/**/(min-width: 1px){}"))
        '(".b\\:c-\\[\\'\\'\\]::before{x:''}.t::after{content:'a  b'}"
          ".a{font-family:x\\;}.b{color:red}"
          ".x\\} .y,.w\\: .z,.e\\, .f{}"
          ".u\\31  .v{}"
          ".p:hover,.q.r,a b{}"
          "@media screen and/**/(min-width:1px){}"))
  (test "a build minifies scoped styles and stylesheets"
        (styled "min-on" #f)
        '(#t "a{color :blue}"))
  (test "(minify . #f) keeps them as written"
        (styled "min-off" "((minify . #f))")
        '(#f "a {\n  color : blue ;\n}\n"))
  (test "dev doesn't minify"
        (parameterize ([current-dev? #t]) (minify-output?))
        #f))

;; chezstro-2tg.5
(group "fonts"
  (define google-css "/* cyrillic */\n@font-face {\n  font-family: 'Inter';\n  font-style: normal;\n  font-weight: 400;\n  font-display: swap;\n  src: url(https://fonts.gstatic.com/c.woff2) format('woff2');\n  unicode-range: U+0400-045F;\n}\n/* latin */\n@font-face {\n  font-family: 'Inter';\n  font-style: normal;\n  font-weight: 400;\n  font-display: swap;\n  src: url(https://fonts.gstatic.com/l.woff2) format('woff2');\n  unicode-range: U+0000-00FF;\n}\n/* latin */\n@font-face {\n  font-family: 'Inter';\n  font-style: normal;\n  font-weight: 700;\n  font-display: swap;\n  src: url(https://fonts.gstatic.com/l.woff2) format('woff2');\n  unicode-range: U+0000-00FF;\n}\n")
  ;; a fake curl on PATH: the CSS above for the css2 URL, bytes for files
  (define fake-bin (path-join tmp "fake-curl-bin"))
  (define fake-ready
   (begin
    (mkdir-p fake-bin)
    (write-file-string (path-join tmp "google.css") google-css)
    (write-file-string (path-join fake-bin "curl")
    (string-append "#!/bin/sh\nout=''; url=''\nwhile [ $# -gt 0 ]; do case \"$1\" in -o) out=\"$2\"; shift;; -A) shift;; --) url=\"$2\"; shift;; esac; shift; done\n"
                   "echo \"$url\" >> " (path-join tmp "curl.log") "\n"
                   "case \"$url\" in *css2*) cp " (path-join tmp "google.css") " \"$out\";; *) printf 'wOF2:%s' \"$url\" > \"$out\";; esac\n"
                   "[ -n \"$FAKE_BAD\" ] && echo '<html>login</html>' > \"$out\"\nexit 0\n"))
    (chmod (path-join fake-bin "curl") #o755)))
  (define (with-fake-curl thunk)
    (let ([old (getenv "PATH")])
      (dynamic-wind (lambda () (putenv "PATH" (string-append fake-bin ":" old))) thunk (lambda () (putenv "PATH" old)))))
  (define inter "((name . \"Inter\") (css-variable . \"--font-inter\") (provider . google) (weights 400 700) (subsets latin) (fallbacks \"Helvetica Neue\" \"sans-serif\"))")
  (define (string-split-on s sep)
    (let loop ([i 0] [acc '()])
      (let ([j (let find ([k i]) (cond [(> (+ k (string-length sep)) (string-length s)) #f]
                                       [(string=? (substring s k (+ k (string-length sep))) sep) k]
                                       [else (find (+ k 1))]))])
        (if j (loop (+ j (string-length sep)) (cons (substring s i j) acc)) (reverse (cons (substring s i (string-length s)) acc))))))
  (define (font-site name fonts page . files)
    (make-project name (append `(("chezstro.config.ss" . ,(string-append "((fonts . (" fonts ")))")) ("src/pages/index.ss" . ,page)) files)))
  (define head-page "`(html (head (Font (@ (css-variable \"--font-inter\") (preload #t)))) (body (p \"x\")))")
  (test "parse Google's CSS"
        (map (lambda (f) (list (car f) (caddr f) (cadddr f))) (parse-google-css google-css))
        '(("cyrillic" "400" "https://fonts.gstatic.com/c.woff2") ("latin" "400" "https://fonts.gstatic.com/l.woff2") ("latin" "700" "https://fonts.gstatic.com/l.woff2")))
  (test "Google: one file for both weights, preloaded once, subsets filtered"
        (with-fake-curl
          (lambda ()
            (let ([root (font-site "fonts-google" inter head-page)])
              (build-site root)
              (let ([html (read-file-string (path-join root "dist" "index.html"))]
                    [assets (directory-list (path-join root "dist" "_assets"))])
                (list (length assets)
                      (- (length (string-split-on html "rel=\"preload\"")) 1)
                      (contains? html "font-weight:700")
                      (contains? html "U+0400")
                      (contains? html "--font-inter:\"Inter\", \"Helvetica Neue\", sans-serif"))))))
        '(1 1 #t #f #t))
  (test "Google files are cached: a second build doesn't download"
        (with-fake-curl
          (lambda ()
            (let ([root (font-site "fonts-cache" inter head-page)] [log (path-join tmp "curl.log")])
              (build-site root)
              (when (file-exists? log) (delete-file log))
              (build-site root)
              (file-exists? log))))
        #f)
  (test "local fonts"
        (let ([root (font-site "fonts-local"
                      "((name . \"Brand\") (css-variable . \"--font-brand\") (provider . local) (src ((path . \"src/fonts/b.woff2\") (weight . 400)) ((path . \"src/fonts/b-i.ttf\") (weight . 700) (style . italic))))"
                      "`(html (head (Font (@ (css-variable \"--font-brand\")))) (body))"
                      '("src/fonts/b.woff2" . "aaa") '("src/fonts/b-i.ttf" . "bbb"))])
          (build-site root)
          (let ([html (read-file-string (path-join root "dist" "index.html"))])
            (list (length (directory-list (path-join root "dist" "_assets")))
                  (contains? html "format(\"truetype\")") (contains? html "font-style:italic") (contains? html "rel=\"preload\""))))
        '(2 #t #t #f))
  (test "a project's own Font component wins"
        (let ([root (font-site "fonts-own" inter "`(html (head (Font)) (body))" '("src/components/Font.ss" . "(define-component (Font) `(meta (@ (name \"mine\"))))"))])
          (build-site root)
          (contains? (read-file-string (path-join root "dist" "index.html")) "<meta name=\"mine\">"))
        #t)
  (test "the preload follows the configured subsets, not Google's order"
        (with-fake-curl
          (lambda ()
            (let ([root (font-site "fonts-order" "((name . \"Inter\") (css-variable . \"--font-inter\") (provider . google) (subsets latin cyrillic))" head-page)])
              (build-site root)
              (let* ([html (read-file-string (path-join root "dist" "index.html"))]
                     [links (cdr (string-split-on html "rel=\"preload\""))])
                (list (length links) (contains? html "U+0400"))))))
        '(1 #t))
  (test "ttf preloads say font/ttf"
        (let ([root (font-site "fonts-ttf" "((name . \"B\") (css-variable . \"--b\") (provider . local) (src \"src/fonts/b.ttf\"))"
                      "`(html (head (Font (@ (css-variable \"--b\") (preload #t)))) (body))" '("src/fonts/b.ttf" . "x"))])
          (build-site root)
          (contains? (read-file-string (path-join root "dist" "index.html")) "type=\"font/ttf\""))
        #t)
  (test "a page instead of a font isn't cached"
        (let ([root (font-site "fonts-bad" inter head-page)])
          (list (with-fake-curl
                  (lambda ()
                    (putenv "FAKE_BAD" "1")
                    (dynamic-wind void
                      (lambda () (guard (c [#t (and (contains? (condition-message c) "didn't answer with a font") 'refused)]) (build-site root)))
                      (lambda () (putenv "FAKE_BAD" "")))))
                (let ([d (path-join root ".chezstro-cache" "fonts")]) (if (file-directory? d) (length (directory-list d)) 0))))
        '(refused 0))
  (test "on demand, fonts come from the build, not a download"
        (with-fake-curl
          (lambda ()
            (let* ([root (make-project "fonts-od" `(("chezstro.config.ss" . ,(string-append "((output . server) (fonts . (" inter ")))"))
                                                    ("src/pages/index.ss" . ,head-page)))]
                   [log (path-join tmp "curl.log")]
                   [p (build-result-project (build-site root))]
                   [assets (length (directory-list (path-join root "dist" "_assets")))])
              (when (file-exists? log) (delete-file log))
              (let ([res (render-on-demand p (car (project-on-demand p)) '() (make-request "GET" "/" "/" '() (make-bytevector 0)))])
                (list assets (contains? (response-body res) "@font-face") (file-exists? log))))))
        '(1 #t #f))
  (test-error "an unknown css-variable" (build-site (font-site "fonts-unknown" inter "`(Font (@ (css-variable \"--font-x\")))"))
        "no font with css-variable \"--font-x\"")
  (test-error "a missing local file"
        (build-site (font-site "fonts-missing" "((name . \"B\") (css-variable . \"--b\") (provider . local) (src ((path . \"nope.woff2\"))))" "`(Font (@ (css-variable \"--b\")))"))
        "no file nope.woff2"))
;; chezstro-2tg.8
(group "streaming"
  (define c-socketpair (foreign-procedure "socketpair" (int int int u8*) int))
  (define c-read (foreign-procedure "read" (int u8* size_t) ssize_t))
  (define c-close (foreign-procedure "close" (int) int))
  ;; what send-stream writes, as text
  (define (wire proc http11 . head)
    (let ([fds (make-bytevector 8 0)])
      (c-socketpair 1 1 0 fds)
      (let ([a (bytevector-s32-native-ref fds 0)] [b (bytevector-s32-native-ref fds 4)])
        (parameterize ([client-http11? http11])
          (send-stream b 200 "text/plain" proc (pair? head) '("X-A: 1") "/t"))
        (c-close b)
        (let loop ([acc '()])
          (let* ([buf (make-bytevector 4096)] [n (c-read a buf 4096)])
            (if (<= n 0)
                (begin (c-close a) (utf8->string (apply bytevector-append* (reverse acc))))
                (loop (cons (let ([c (make-bytevector n)]) (bytevector-copy! buf 0 c 0 n) c) acc))))))))
  (define (bytevector-append* . bvs)
    (let ([out (make-bytevector (apply + (map bytevector-length bvs)))])
      (let loop ([bvs bvs] [i 0]) (unless (null? bvs) (bytevector-copy! (car bvs) 0 out i (bytevector-length (car bvs))) (loop (cdr bvs) (+ i (bytevector-length (car bvs))))))
      out))
  (define (body-of text) (substring text (+ 4 (string-contains text "\r\n\r\n")) (string-length text)))
  (define kept #f)
  ;; the producer of an on-demand stream, run with a collecting send
  (define (run-stream files)
    (let* ([root (make-project (car files) (cdr files))]
           [p (build-result-project (build-site root))]
           [res (render-on-demand p (car (project-on-demand p)) '() (make-request "GET" "/" "/?q=hi" '() (make-bytevector 0)))]
           [out '()])
      (guard (c [#t (list 'error (condition-message c))])
        ((stream-body-proc (response-body res)) (lambda (x) (set! out (cons (if (bytevector? x) (utf8->string x) x) out))))
        (apply string-append (reverse out)))))

;; chezstro-m3c
  ;; one request through serve-request, as the client reads it
  (define (serve-wire p raw)
    (let ([fds (make-bytevector 8 0)])
      (c-socketpair 1 1 0 fds)
      (let ([a (bytevector-s32-native-ref fds 0)] [b (bytevector-s32-native-ref fds 4)])
        (parameterize ([current-output-port (open-output-string)])   ; the request log
          (serve-request b "GET" raw '() (make-bytevector 0) (project-out-dir p) "/" (real-time) '() p))
        (c-close b)
        (let loop ([acc '()])
          (let* ([buf (make-bytevector 4096)] [n (c-read a buf 4096)])
            (if (<= n 0)
                (begin (c-close a) (utf8->string (apply bytevector-append* (reverse acc))))
                (loop (cons (let ([c (make-bytevector n)]) (bytevector-copy! buf 0 c 0 n) c) acc))))))))
  (let ([with-page (build-result-project (build-site (make-project "od-500" '(("src/pages/500.ss" . "'(h1 \"our 500\")")
                                                                            ("src/pages/boom.ss" . "(define prerender #f)\n(car '())")))))]
        [without (build-result-project (build-site (make-project "od-500-bare" '(("src/pages/index.ss" . "'(p \"x\")")
                                                                                ("src/pages/boom.ss" . "(define prerender #f)\n(car '())")))))])
    (test "an on-demand page's error serves the site's 500 page, with status 500"
          (let ([w (serve-wire with-page "/boom/")]) (list (substring w 0 12) (body-of w)))
          '("HTTP/1.1 500" "<h1>our 500</h1>"))
    (test "and the bare one when the site has none"
          (let ([w (serve-wire without "/boom/")]) (list (substring w 0 12) (body-of w)))
          '("HTTP/1.1 500" "<h1>500 Internal Server Error</h1>")))
  (test "chunks, SXML and empty sends"
        (let ([w (wire (lambda (send) (send "hello") (send "") (send (string->utf8 "é"))) #t)])
          (list (contains? w "Transfer-Encoding: chunked") (contains? w "X-A: 1") (contains? w "Content-Length")
                (body-of w)))
        '(#t #t #f "5\r\nhello\r\n2\r\né\r\n0\r\n\r\n"))
  (test "a send kept after the stream ended is dead"
        (begin
          (wire (lambda (send) (set! kept send) (send "a")) #t)
          (guard (c [#t (condition-message c)]) (kept "late") 'wrote))
        "the stream has ended (the client went away, or the response is finished)")
  (test "HTTP/1.0: no chunks, closed after"
        (let ([w (wire (lambda (send) (send "a") (send "b")) #f)])
          (list (contains? w "Transfer-Encoding") (contains? w "Connection: close") (body-of w)))
        '(#f #t "ab"))
  (test "an error cuts the stream short"
        (body-of (wire (lambda (send) (send "a") (error 'x "boom")) #t))
        "1\r\na\r\n")
  (test "HEAD sends the head only" (body-of (wire (lambda (send) (send "a")) #t 'head)) "")
  (test-error "stream-response wants (lambda (send) ...)" (stream-response (lambda () 1)) "procedure of one argument")
  (test-error "a prerendered page can't stream"
        (build-site (make-project "stream-pre" '(("chezstro.config.ss" . "()")
                                                 ("src/pages/index.ss" . "(stream-response (lambda (send) (send \"x\")))"))))
        "needs a server")
  (test "the producer has the request, locals and components; SXML is expanded"
        (run-stream '("stream-ctx" ("chezstro.config.ss" . "((output . server) (title . \"T\"))")
                      ("src/middleware.ss" . "(define (on-request next) (local-set! 'who \"mw\") (next))")
                      ("src/components/Card.ss" . "(define-component (Card t) `(b ,t))")
                      ("src/pages/index.ss" . "(stream-response (lambda (send) (send (format \"~a ~a ~a \" (request-query \"q\") (local-ref 'who) (config-ref 'title))) (send '(p (Card (@ (t \"c\")))))))")))
        "hi mw T <p><b>c</b></p>")
  (test "headers and the session are sealed inside the producer"
        (list (run-stream '("stream-seal1" ("chezstro.config.ss" . "((output . server))")
                            ("src/pages/index.ss" . "(stream-response (lambda (send) (set-header! \"X\" \"1\")))")))
              (run-stream '("stream-seal2" ("chezstro.config.ss" . "((output . server))")
                            ("src/pages/index.ss" . "(stream-response (lambda (send) (send (format \"~a\" (session-get 'n 0))) (session-set! 'n 1)))"))))
        '((error "the headers were already sent: set status, headers and cookies before returning the stream-response")
          (error "the session cookie was already sent: change the session before returning the stream-response")))
  (test-error "send rejects other values"
        (let ([r (run-stream '("stream-bad" ("chezstro.config.ss" . "((output . server))") ("src/pages/index.ss" . "(stream-response (lambda (send) (send 42)))")))])
          (if (pair? r) (error 't (cadr r)) r))
        "send takes a string, a bytevector or an SXML element")
  (test "on demand, a stream passes through the middleware"
        (let* ([root (make-project "stream-od" '(("chezstro.config.ss" . "((output . server))")
                                                ("src/middleware.ss" . "(define (on-request next) (set-header! \"X-Mw\" \"1\") (next))")
                                                ("src/pages/index.ss" . "(stream-response (lambda (send) (send \"x\")))")))]
               [p (build-result-project (build-site root))]
               [res (render-on-demand p (car (project-on-demand p)) '() (make-request "GET" "/" "/" '() (make-bytevector 0)))])
          (list (procedure? (stream-body-proc (response-body res))) (assoc "X-Mw" (response-headers res))))
        '(#t ("X-Mw" . "1"))))

;; chezstro-pfu.7.2
(group "keep-alive"
  (define c-socketpair (foreign-procedure "socketpair" (int int int u8*) int))
  (define c-write (foreign-procedure "write" (int u8* size_t) ssize_t))
  (define c-close (foreign-procedure "close" (int) int))
  ;; feed text into one end, close it, read requests from the other
  (define (requests text)
    (let ([fds (make-bytevector 8 0)])
      (c-socketpair 1 1 0 fds)   ; AF_UNIX, SOCK_STREAM
      (let ([a (bytevector-s32-native-ref fds 0)] [b (bytevector-s32-native-ref fds 4)] [bv (string->utf8 text)])
        (c-write a bv (bytevector-length bv))
        (c-close a)
        (let loop ([pending #vu8()] [acc '()])
          (let-values ([(r left) (read-request-head b pending 2000)])
            (if (pair? r)
                (loop left (cons (list (car (string-split (car r) #\return)) (utf8->string (cdr r))) acc))
                (begin (c-close b) (reverse (cons r acc)))))))))
  (test "pipelined requests"
        (requests "GET /a HTTP/1.1\r\nHost: x\r\n\r\nPOST /b HTTP/1.1\r\nContent-Length: 5\r\n\r\nhelloGET /c HTTP/1.1\r\n\r\n")
        '(("GET /a HTTP/1.1" "") ("POST /b HTTP/1.1" "hello") ("GET /c HTTP/1.1" "") #f))
  (test "body split from the next request" (requests "POST /b HTTP/1.1\r\nContent-Length: 3\r\n\r\nabcdefGET")
        '(("POST /b HTTP/1.1" "abc") #f))
  (test "chunked refused" (requests "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n") '(chunked))
  (test "content-length is strict (no smuggling)"
        (map (lambda (cl) (requests (string-append "POST /a HTTP/1.1\r\n" cl "\r\n\r\nGET /smuggled HTTP/1.1\r\n\r\n")))
             '("Content-Length: abc" "Content-Length: 0\r\nContent-Length: 26" "Content-Length: 26, 26"
               "Content-Length : 26" "Content-Length: +26" "Content-Length: #x1a"))
        '((bad) (bad) (bad) (bad) (bad) (bad)))
  (test "repeated equal lengths are fine" (requests "POST /a HTTP/1.1\r\nContent-Length: 2\r\nContent-Length: 2\r\n\r\nhi")
        '(("POST /a HTTP/1.1" "hi") #f))
  (test "blank lines before a request" (requests "GET /a HTTP/1.1\r\n\r\n\r\n\r\nGET /b HTTP/1.1\r\n\r\n")
        '(("GET /a HTTP/1.1" "") ("GET /b HTTP/1.1" "") #f)))

;; chezstro-pfu.4
(group "server islands"
  (define greeting
    "(define-component (Greeting user) `(p (@ (class \"hi\")) \"Hello \" ,user \", theme=\" ,(or (request-cookie \"theme\") \"none\") (style \"p.hi { color: red }\")))
     (define-component (Other) `(p \"other\"))")
  (define (si-site name page)
    (make-project name `(("chezstro.config.ss" . "()") ("src/components/Greeting.ss" . ,greeting) ("src/pages/index.ss" . ,page))))
  (define island-page "`(html (body (server-island (@ (component \"Greeting\") (props ((user . \"ada-secret\")))) (p \"Loading\"))))")
  ;; the island's URL in the built page
  (define (island-src root)
    (let* ([html (read-file-string (path-join root "dist" "index.html"))]
           [i (+ (string-contains html "data-src=\"") 10)])
      (substring html i (string-index-from html #\" i))))
  (define (fetch-island root raw . cookie)
    (let* ([p (open-project root #f)]
           [q (string-index raw #\?)]
           [path (if q (substring raw 0 q) raw)]
           [name (substring path (+ 1 (string-last-index path #\/)) (string-length path))])
      (let ([res (render-server-island p name (make-request "GET" path raw (if (pair? cookie) `(("cookie" . ,(car cookie))) '()) (make-bytevector 0)))])
        (list (response-status res) (response-body res)))))
  (define (string-last-index s c)
    (let loop ([i (- (string-length s) 1)]) (cond [(< i 0) #f] [(char=? (string-ref s i) c) i] [else (loop (- i 1))])))
  (test "sodium round trip; a changed token or another name doesn't open"
        (let* ([k (random-bytes 32)] [t (aead-encrypt k (string->utf8 "x") (string->utf8 "A"))])
          (list (utf8->string (aead-decrypt k t (string->utf8 "A")))
                (aead-decrypt k t (string->utf8 "B"))
                (let ([b (bytevector-copy t)]) (bytevector-u8-set! b 30 (bitwise-xor 1 (bytevector-u8-ref b 30))) (aead-decrypt k b (string->utf8 "A")))
                (base64url-encode (string->utf8 "hi?>")) (base64url-decode "aGk_Pg==")))
        '("x" #f #f "aGk_Pg" #vu8(104 105 63 62)))
  (test "the page has a placeholder and no props in the clear; the key is private"
        (let ([root (si-site "si-page" island-page)])
          (build-site root)
          (let ([html (read-file-string (path-join root "dist" "index.html"))])
            (list (contains? html "<chez-server-island data-component=\"Greeting\"")
                  (contains? html "<p>Loading</p>")
                  (contains? html "ada-secret")
                  (bitwise-and (get-mode (islands-key-file root)) #o077))))
        '(#t #t #f 0))
  (test "the island renders with its props, styles and the request"
        (let ([root (si-site "si-render" island-page)])
          (build-site root)
          (let ([r (fetch-island root (island-src root) "theme=dark")])
            (list (car r) (contains? (cadr r) "Hello ada-secret, theme=dark") (contains? (cadr r) "<style>"))))
        '(200 #t #t))
  (test "changed tokens, other components and unknown names"
        (let* ([root (si-site "si-bad" island-page)] [_ (build-site root)] [src (island-src root)]
               [i (- (or (string-index src #\&) (string-length src)) 4)]   ; in the token
               [bad (string-append (substring src 0 i) (if (char=? (string-ref src i) #\A) "B" "A") (substring src (+ i 1) (string-length src)))])
          (list (car (fetch-island root bad))
                (car (fetch-island root (string-replace-all src "Greeting" "Other")))
                (car (fetch-island root "/_server-islands/Nope?p=x"))
                (car (fetch-island root "/_server-islands/Greeting"))))
        '(400 400 404 400))
  (test "CHEZSTRO_ISLANDS_KEY: tokens made with it open only with it"
        (let ([root (si-site "si-envkey" island-page)])
          (dynamic-wind
            (lambda () (putenv "CHEZSTRO_ISLANDS_KEY" (base64url-encode (make-bytevector 32 7))))
            (lambda ()
              (build-site root)
              (let ([ok (car (fetch-island root (island-src root)))])
                (putenv "CHEZSTRO_ISLANDS_KEY" (base64url-encode (make-bytevector 32 8)))
                (list ok (car (fetch-island root (island-src root))) (file-exists? (islands-key-file root)))))
            (lambda () (putenv "CHEZSTRO_ISLANDS_KEY" ""))))
        '(200 400 #f))
  (test-error "a bad CHEZSTRO_ISLANDS_KEY"
        (dynamic-wind
          (lambda () (putenv "CHEZSTRO_ISLANDS_KEY" "short"))
          (lambda () (build-site (si-site "si-badkey" island-page)))
          (lambda () (putenv "CHEZSTRO_ISLANDS_KEY" "")))
        "CHEZSTRO_ISLANDS_KEY must be 32 bytes")
  (test "a component's own Cache-Control wins"
        (let ([root (make-project "si-cache" `(("chezstro.config.ss" . "()")
                                               ("src/components/C.ss" . "(define-component (C) (set-header! \"Cache-Control\" \"public, max-age=60\") `(p \"c\"))")
                                               ("src/pages/index.ss" . "`(server-island (@ (component \"C\")))")))])
          (build-site root)
          (let* ([p (open-project root #f)] [raw (island-src root)] [path (substring raw 0 (string-index raw #\?))])
            (filter (lambda (h) (string-ci=? (car h) "cache-control"))
                    (response-headers (render-server-island p "C" (make-request "GET" path raw '() (make-bytevector 0)))))))
        '(("Cache-Control" . "public, max-age=60")))
  (test "the same props give the same token; islands.js is written"
        (let ([root (si-site "si-same" island-page)])
          (build-site root)
          (let ([a (island-src root)])
            (build-site root)
            (list (string=? a (island-src root))
                  (file-exists? (path-join root "dist" "_chezstro" "islands.js")))))
        '(#t #t))
  (test "CHEZSTRO_ISLANDS_KEY from .env"
        (let ([root (make-project "si-dotenv" `(("chezstro.config.ss" . "()") ("src/components/Greeting.ss" . ,greeting)
                                                ("src/pages/index.ss" . ,island-page)
                                                (".env" . ,(string-append "CHEZSTRO_ISLANDS_KEY=" (base64url-encode (make-bytevector 32 9)) "\n"))))])
          (build-site root)
          (list (file-exists? (islands-key-file root)) (car (fetch-island root (island-src root)))))
        '(#f 200))
  (test "on-demand pages get a fresh token on every request"
        (let* ([root (make-project "si-od" `(("chezstro.config.ss" . "()") ("src/components/Greeting.ss" . ,greeting)
                                             ("src/pages/index.ss" . ,(string-append "(define prerender #f)\n" island-page))))]
               [r (build-site root)]
               [p (open-project root #f)]
               [route (car (project-on-demand p))]
               [get (lambda () (let ([b (response-body (render-on-demand p route '() (make-request "GET" "/" "/" '() (make-bytevector 0))))])
                                 (let ([i (+ (string-contains b "data-src=\"") 10)]) (substring b i (string-index-from b #\" i)))))]
               [a (get)] [b (get)])
          (list (string=? a b) (car (fetch-island root a)) (car (fetch-island root b))))
        '(#f 200 200))
  ;; chezstro-2tg.9
  (test "the server can tell when its key isn't the build's"
        (let ([root (si-site "si-keyid" island-page)])
          (build-site root)
          (let ([ok (islands-key-mismatch root)])
            (delete-file (islands-key-file root))
            (let ([none (islands-key-mismatch root)])
              (write-file-string (islands-key-file root) (string-append (base64url-encode (make-bytevector 32 1)) "\n"))
              (let ([other (islands-key-mismatch root)])
                (write-file-string (path-join root "src" "pages" "index.ss") "\"no islands\"")
                (build-site root)
                (list ok (and none #t) (and other #t) (islands-key-mismatch root))))))
        '(#f #t #t #f))
  (test "two processes making the key at once agree on it"
        (let* ([root (si-site "si-race" island-page)]
               [script (path-join root "mk.ss")])
          ;; each prints the key it used for a token
          (write-file-string script
            (format "(import (chezscheme) (chezstro context) (chezstro server-islands) (chezstro sodium))
                     (parameterize ([current-root ~s]) (display (server-island-token \"X\" '((n . 1)))))" root))
          (let* ([start (lambda () (let-values ([(to from err pid) (open-process-ports (format "chez -q --libdirs lib --script ~a" script) (buffer-mode block) (native-transcoder))]) from))]
                 [a (start)] [b (start)]   ; both running before either is read
                 [ra (get-string-all a)] [rb (get-string-all b)])
            ;; built-page tokens are repeatable: equal only when both used one key
            (close-port a) (close-port b)
            (list (> (string-length ra) 10) (equal? ra rb) (equal? (parameterize ([current-root root]) (server-island-props "X" ra)) '((n . 1))))))
        '(#t #t #t))
  (test "chezstro check's build leaves the key id alone"
        (let ([root (si-site "si-checkid" island-page)])
          (build-site root)
          (let ([id (read-file-string (islands-key-id-file root))])
            (write-file-string (path-join root "src" "pages" "index.ss") "\"no islands now\"")
            (parameterize ([build-out-dir-override (path-join root "check-out")]) (build-site root))
            (equal? id (read-file-string (islands-key-id-file root)))))
        #t)
  (test-error "a page component shadowing src/components"
        (build-site (si-site "si-shadow" "(define-component (Greeting user) `(p \"local\"))\n`(server-island (@ (component \"Greeting\") (props ((user . \"x\")))))"))
        "Greeting is defined in the page")
  (test-error "a component defined in the page"
        (build-site (si-site "si-local" "(define-component (Local) `(p \"l\"))\n`(server-island (@ (component \"Local\")))"))
        "Local is defined in the page")
  (test-error "an unknown component" (build-site (si-site "si-unknown" "`(server-island (@ (component \"Nope\")))"))
        "no component Nope")
  (test-error "props that aren't data"
        (build-site (si-site "si-proc" "`(server-island (@ (component \"Greeting\") (props ((user . ,car)))))"))
        "props must be plain data"))

;; chezstro-ui2.11
(group "live collections"
  (define root
    (make-project "live"
      '(("src/content/config.ss" . "(define calls (box 0))\n(define-collection products\n  (loader (live-loader (lambda (filter) (set-box! calls (+ 1 (unbox calls))) (filter-it filter (list '((id . \"a\") (title . \"Apple\") (price . 3)) '((id . \"b\") (title . \"Bean\") (price . 1)))))\n                       (lambda (id) (and (string=? id \"b\") '((id . \"b\") (title . \"Bean!\") (price . 1))))))\n  (title string) (price number))\n(define (filter-it f l) (if f (filter (lambda (r) (< (cdr (assq 'price r)) f)) l) l))\n(define-collection gadgets (loader (live-loader (lambda () (list '((id . \"g\") (title . 5)))))) (title string))\n(define-collection reviews (loader (file \"data/reviews.json\")) (product (reference products)))")
        ("data/reviews.json" . "[{\"id\": \"r1\", \"product\": \"b\"}]")
        ("src/pages/rev.ss" . "(define prerender #f)\n`(p ,(entry-ref (get-entry (entry-ref (car (get-collection 'reviews)) 'product)) 'title))")
        ("src/pages/shop.ss" . "(define prerender #f)\n(define all (get-live-collection 'products))\n(define again (get-live-collection 'products))\n(define cheap (get-live-collection 'products 2))\n`(p ,(format \"~a|~a|~a|~a|~a\" (map entry-id all) (map entry-id cheap) (entry-ref (get-live-entry 'products \"b\") 'title) (get-live-entry 'products \"zz\") (unbox calls)))")
        ("src/pages/bad.ss" . "(define prerender #f)\n`(p ,(length (get-live-collection 'gadgets)))")
        ("src/pages/static.ss" . "`(p ,(length (get-live-collection 'products)))")
        ("src/pages/index.ss" . "`(p ,(length (get-collection 'products)))"))))
  (test "loaded per request, filtered, each call once, an entry from its own loader"
        (let ([c (open-container root)])
          (list (render-page-html c "/shop/") (render-page-html c "/shop/")))
        '("<p>(a b)|(b)|Bean!|#f|2</p>" "<p>(a b)|(b)|Bean!|#f|4</p>"))
  (test "a reference to a live entry is followed per request"
        (render-page-html (open-container root) "/rev/")
        "<p>Bean!</p>")
  (test-error "a live loader's procedures are checked when it's made"
              (eval '(live-loader (lambda (a b) '())) (environment '(chezscheme) '(chezstro content)))
              "expected a procedure of no argument or one")
  (test-error "records are checked against the fields"
              (render-page-html (open-container root) "/bad/")
              "field `title` should be string")
  (test-error "not in a prerendered page"
              (render-page-html (open-container root) "/static/")
              "products is a live collection, loaded per request")
  (test-error "nor with get-collection"
              (render-page-html (open-container root) "/")
              "products is a live collection: read it per request with (get-live-collection 'products)"))

;; chezstro-ui2.10
(group "ready-made integrations"
  (define (site name config files)
    (let ([root (make-project name (cons (cons "chezstro.config.ss" config)
                                         (cons '("src/pages/index.ss" . "`(html (head (title \"x\")) (body))") files)))])
      (build-site root)
      root))
  (define (out root f) (let ([p (path-join root "dist" f)]) (and (file-exists? p) (read-file-string p))))
  (test "robots: every crawler by default, the sitemap when there's a site"
        (list (out (site "rb1" "((site . \"https://ex.com\") (integrations . (\"robots\")))" '()) "robots.txt")
              (out (site "rb2" "((integrations . (\"robots\")))" '()) "robots.txt"))
        '("User-agent: *\nAllow: /\n\nSitemap: https://ex.com/sitemap.xml\n" "User-agent: *\nAllow: /\n\n"))
  (test "robots: policies; public/robots.txt wins"
        (list (out (site "rb3" "((integrations . (\"robots\")) (robots . ((policies . (((user-agent . (\"A\" \"B\")) (disallow . \"/x/\") (crawl-delay . 5))))))))" '()) "robots.txt")
              (out (site "rb4" "((integrations . (\"robots\")))" '(("public/robots.txt" . "mine"))) "robots.txt"))
        '("User-agent: A\nUser-agent: B\nDisallow: /x/\nCrawl-delay: 5\n\n" "mine"))
  (test-error "robots: unknown keys" (site "rb5" "((integrations . (\"robots\")) (robots . ((policies . (((agent . \"A\")))))))" '()) "unknown key agent")
  (test "analytics: scripts in the head of built pages, Google's setup in a file"
        (let ([root (site "an1" "((integrations . (\"analytics\")) (analytics . ((plausible . \"ex.com\") (google . \"G-1\"))))" '())])
          (list (contains? (out root "index.html") "<script defer data-domain=\"ex.com\" src=\"https://plausible.io/js/script.js\"></script><script async src=\"https://www.googletagmanager.com/gtag/js?id=G-1\"></script><script src=\"/_chezstro/gtag.js\"></script></head>")
                (contains? (out root "_chezstro/gtag.js") "gtag('config', 'G-1');")))
        '(#t #t))
  (test "analytics: not in chezstro dev"
        (let ([root (make-project "an2" '(("chezstro.config.ss" . "((integrations . (\"analytics\")) (analytics . ((fathom . \"ABC\"))))")
                                          ("src/pages/index.ss" . "`(html (head (title \"x\")) (body))")))])
          (build-site root #t)
          (contains? (out root "index.html") "usefathom"))
        #f)
  (test-error "analytics: ids are checked" (site "an3" "((integrations . (\"analytics\")) (analytics . ((plausible . \"a\\\"b\"))))" '()) "expected an id or domain")
  (test "rss-feed: absolute links, dates, categories, escaped content"
        (out (site "rss1" "((site . \"https://ex.com\"))"
                   '(("src/pages/rss.xml.ss" . "(rss-feed `((title . \"F\") (description . \"D\") (items . (((title . \"A&B\") (link . \"/a/\") (pub-date . \"2026-03-07\") (categories . (\"x\")) (content . \"<p>c</p>\"))))))")))
             "rss.xml")
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?><rss version=\"2.0\" xmlns:content=\"http://purl.org/rss/1.0/modules/content/\"><channel><title>F</title><link>https://ex.com/</link><description>D</description><item><title>A&amp;B</title><link>https://ex.com/a/</link><guid isPermaLink=\"true\">https://ex.com/a/</guid><pubDate>Sat, 07 Mar 2026 00:00:00 GMT</pubDate><category>x</category><content:encoded>&lt;p&gt;c&lt;/p&gt;</content:encoded></item></channel></rss>")
  (test-error "robots: a misspelt setting is an error, not an open door"
              (site "rb6" "((integrations . (\"robots\")) (robots . ((policy . (((disallow . \"/\")))))))" '())
              "takes (policies . (...))")
  (test "analytics: a page without </head> gets them after its doctype"
        (let ([root (make-project "an4" '(("chezstro.config.ss" . "((integrations . (\"analytics\")) (analytics . ((plausible . \"a.com,b.com\"))))")
                                          ("src/pages/index.ss" . "`(html (body (p \"x\")))")))])
          (build-site root)
          (contains? (out root "index.html") "data-domain=\"a.com,b.com\""))
        #t)
  (test "rss-feed: a time and its zone become GMT"
        (contains? (out (site "rss3" "((site . \"https://ex.com\"))"
                              '(("src/pages/rss.xml.ss" . "(rss-feed '((title . \"F\") (description . \"D\") (items . (((title . \"A\") (link . \"/a/\") (pub-date . \"2026-03-07T01:00:00+05:00\"))))))")))
                        "rss.xml")
                   "<pubDate>Fri, 06 Mar 2026 20:00:00 GMT</pubDate>")
        #t)
  (test-error "rss-feed: a date it can't read is an error"
              (site "rss4" "((site . \"https://ex.com\"))"
                    '(("src/pages/rss.xml.ss" . "(rss-feed '((title . \"F\") (description . \"D\") (items . (((title . \"A\") (link . \"/a/\") (pub-date . \"March 7, 2026\"))))))")))
              "pub-date \"March 7, 2026\": give")
  (test-error "rss-feed: a link is a path from the root or a URL"
              (site "rss5" "((site . \"https://ex.com\"))"
                    '(("src/pages/rss.xml.ss" . "(rss-feed '((title . \"F\") (description . \"D\") (items . (((title . \"A\") (link . \"a/b\"))))))")))
              "give a path from the site's root")
  (test-error "rss-feed needs a site"
              (site "rss2" "()" '(("src/pages/rss.xml.ss" . "(rss-feed '((title . \"F\") (description . \"D\")))")))
              "set (site . \"https://your.domain\")"))

;; chezstro-pfu.6
(group "content loaders"
  (define (loader-site name config files page)
    (make-project name (append `(("chezstro.config.ss" . "()")
                                 ("src/content/config.ss" . ,config)
                                 ("src/pages/index.ss" . ,page))
                               files)))
  (define (built root) (build-site root) (read-file-string (path-join root "dist" "index.html")))
  (test "glob: nested files, _ skipped, JSON entries"
        (built (loader-site "ld-glob" "(define-collection notes (loader (glob \"data/notes/**/*.{md,json}\")) (title string))"
                 '(("data/notes/a.md" . "---\ntitle: A\n---\nbody *a*")
                   ("data/notes/deep/b.json" . "{\"title\": \"B\"}")
                   ("data/notes/_draft.md" . "---\ntitle: X\n---\n")
                   ("data/notes/c.txt" . "ignored: no match"))
                 "(format \"~s\" (map (lambda (e) (list (entry-id e) (entry-ref e 'title))) (get-collection \"notes\")))"))
        "((\"a\" \"A\") (\"deep/b\" \"B\"))")
  (test "file: JSON array, JSON keyed object, Scheme datum"
        (built (loader-site "ld-file"
                 "(define-collection a (loader (file \"data/a.json\")) (name string))
                  (define-collection b (loader (file \"data/b.json\")))
                  (define-collection c (loader (file \"data/c.ss\")))"
                 '(("data/a.json" . "[{\"id\": \"ada\", \"name\": \"Ada\"}, {\"id\": 2, \"name\": \"Two\"}]")
                   ("data/b.json" . "{\"x\": {\"n\": 1}, \"y\": {\"n\": 2}}")
                   ("data/c.ss" . "(((id . \"p\") (body . \"# Hi\")))"))
                 "(format \"~s\" (list (map entry-id (get-collection \"a\")) (map (lambda (e) (entry-ref e 'n)) (get-collection \"b\")) (sxml-text (car (render-entry (get-entry \"c\" \"p\"))))))"))
        "((\"ada\" \"2\") (1 2) \"Hi\")")
  (test "procedure loaders, and their cache"
        (let ([root (loader-site "ld-proc"
                      "(define-collection rel (loader (lambda () (write-file-string (src-path \"calls\") \"x\") (list '((id . \"1.0\") (title . \"First\")))) (max-age . 3600)))"
                      '() "(entry-ref (get-entry \"rel\" \"1.0\") 'title)")])
          (build-site root)
          (let ([first (file-exists? (path-join root "src" "calls"))])
            (delete-file (path-join root "src" "calls"))
            (build-site root)
            (list first (file-exists? (path-join root "src" "calls")) (built root))))
        '(#t #f "First"))
  (test "references, one and many"
        (built (loader-site "ld-ref"
                 "(define-collection authors (loader (file \"data/authors.json\")) (name string) (posts (list (reference posts)) '()))
                  (define-collection posts (loader (glob \"data/posts/*.md\")) (title string) (author (reference authors)) (related (list (reference posts)) '()))"
                 '(("data/authors.json" . "[{\"id\": \"ada\", \"name\": \"Ada\", \"posts\": [\"one\"]}]")
                   ("data/posts/one.md" . "---\ntitle: One\nauthor: ada\nrelated: [two]\n---\n")
                   ("data/posts/two.md" . "---\ntitle: Two\nauthor: ada\n---\n"))
                 "(let ([p (get-entry \"posts\" \"one\")]) (format \"~s\" (list (entry-ref (get-entry (entry-ref p 'author)) 'name) (map entry-id (get-entries (entry-ref p 'related))) (reference-collection (entry-ref p 'author)))))"))
        "(\"Ada\" (\"two\") \"authors\")")
  (test-error "a reference to a missing entry"
        (build-site (loader-site "ld-ref-bad"
                      "(define-collection authors (loader (file \"data/a.json\")))
                       (define-collection posts (loader (glob \"data/p/*.md\")) (author (reference authors)))"
                      '(("data/a.json" . "[{\"id\": \"ada\"}]") ("data/p/one.md" . "---\nauthor: bob\n---\n"))
                      "(length (get-collection \"posts\"))"))
        "field `author` refers to authors/bob, which doesn't exist")
  (test-error "duplicate ids"
        (build-site (loader-site "ld-dup" "(define-collection d (loader (glob \"data/*.{md,json}\")))"
                      '(("data/x.md" . "hi") ("data/x.json" . "{}")) "(length (get-collection \"d\"))"))
        "two entries with id \"x\"")
  (test-error "files a glob can't load"
        (build-site (loader-site "ld-ext" "(define-collection d (loader (glob \"data/*\")))"
                      '(("data/x.txt" . "hi")) "(length (get-collection \"d\"))"))
        "can't load data/x.txt")
  (test "a glob with no fixed directory skips dist, hidden and node_modules"
        (let ([root (loader-site "ld-root" "(define-collection d (loader (glob \"**/*.md\")))"
                      '(("README.md" . "hi") (".hidden.md" . "x") ("node_modules/m/a.md" . "x") ("data/.DS_Store" . "x"))
                      "(format \"~s\" (map entry-id (get-collection \"d\")))")])
          (build-site root)
          (write-file-string (path-join root "dist" "stale.md") "x")
          (built root))
        "(\"README\")")
  (test "drafts: a hidden draft's references aren't checked"
        (built (loader-site "ld-draft"
                 "(define-collection a (loader (glob \"data/a/*.md\")))
                  (define-collection p (loader (glob \"data/p/*.md\")) (author (reference a)))"
                 '(("data/a/bob.md" . "---\ndraft: true\n---\n") ("data/p/x.md" . "---\ndraft: true\nauthor: bob\n---\n"))
                 "(format \"~s\" (length (get-collection \"p\")))"))
        "0")
  (test-error "a reference to a hidden draft says so"
        (build-site (loader-site "ld-draft2"
                      "(define-collection a (loader (glob \"data/a/*.md\")))
                       (define-collection p (loader (glob \"data/p/*.md\")) (author (reference a)))"
                      '(("data/a/bob.md" . "---\ndraft: true\n---\n") ("data/p/x.md" . "---\nauthor: bob\n---\n"))
                      "(begin (get-collection \"a\") (length (get-collection \"p\")))"))
        "refers to a/bob, which is a draft")
  (test "a failed reference check isn't cached"
        (let ([root (loader-site "ld-recheck"
                      "(define-collection a (loader (file \"data/a.json\")))
                       (define-collection p (loader (file \"data/p.json\")) (author (reference a)))"
                      '(("data/a.json" . "[{\"id\": \"ada\"}]") ("data/p.json" . "[{\"id\": \"x\", \"author\": \"bob\"}]"))
                      "(length (get-collection \"p\"))")])
          (list (guard (c [#t 'failed]) (build-site root))
                (with-project (open-project root #f)
                  (lambda () (guard (c [#t 'failed-again]) (get-collection "p"))))))
        '(failed failed-again))
  (test "procedure entries render their body; reference defaults are references"
        (built (loader-site "ld-proc-body"
                 "(define-collection a (loader (file \"data/a.json\")))
                  (define-collection n (loader (lambda () (list '((id . 1) (body . \"# Hi\"))))) (author (reference a) \"ada\"))"
                 '(("data/a.json" . "[{\"id\": \"ada\"}]"))
                 "(let ([e (car (get-collection \"n\"))]) (format \"~s\" (list (sxml-text (car (render-entry e))) (length (entry-headings e)) (entry-id (get-entry (entry-ref e 'author))))))"))
        "(\"Hi\" 1 \"ada\")")
  (test "an empty or non-list cache file is refetched"
        (let ([root (loader-site "ld-badcache"
                      "(define-collection r (loader (lambda () (list '((id . \"v\")))) (max-age . 3600)))"
                      '((".chezstro-cache/content/r.ss" . "")) "(entry-id (car (get-collection \"r\")))")])
          (list (built root)
                (begin (write-file-string (path-join root ".chezstro-cache" "content" "r.ss") "42") (built root))))
        '("v" "v"))
  (test "defaults aren't type-checked: (image string #f)"
        (built (loader-site "ld-defaults" "(define-collection blog (image string #f) (kind symbol \"post\"))"
                 '(("src/content/blog/hi.md" . "hi")) "(format \"~s\" (map (lambda (k) (entry-ref (car (get-collection \"blog\")) k)) '(image kind)))"))
        "(#f \"post\")")
  ;; chezstro-pfu.8
  (test "the standalone bundle takes loader data along"
        (let ([root (make-project "ld-bundle" `(("chezstro.config.ss" . "((adapter . standalone) (output . server))")
                                                ("src/content/config.ss" . "(define-collection n (loader (glob \"data/notes/*.md\"))) (define-collection a (loader (file \"data/a.json\")))")
                                                ("data/notes/x.md" . "hi") ("data/notes/.DS_Store" . "x") ("data/notes/private.txt" . "x")
                                                ("data/a.json" . "[{\"id\": \"ada\"}]") ("README.md" . "r")
                                                ("src/pages/index.ss" . "\"x\"")))])
          (write-file-string (path-join root "src" "content" "config.ss")
            "(define-collection n (loader (glob \"data/notes/*.md\"))) (define-collection a (loader (file \"/data/a.json\"))) (define-collection r (loader (glob \"*.md\")))")
          (build-site root)
          (map (lambda (f) (file-exists? (path-join root "dist" "_server" "project" f)))
               '("data/notes/x.md" "data/a.json" "README.md" "data/notes/.DS_Store" "data/notes/private.txt")))
        '(#t #t #t #f #f))
  (test-error "a standalone loader path outside the project"
        (build-site (make-project "ld-bundle-out" `(("chezstro.config.ss" . "((adapter . standalone) (output . server))")
                                                    ("src/content/config.ss" . "(define-collection a (loader (file \"../outside.json\")))")
                                                    ("src/pages/index.ss" . "\"x\""))))
        "is outside the project")
  (test-error "fetch-text wants http(s)" (fetch-text "file:///etc/passwd") "expected an http(s) URL")
  (test "the default loader still works"
        (built (loader-site "ld-default" "(define-collection blog (title string))"
                 '(("src/content/blog/hi.md" . "---\ntitle: Hi\n---\n")) "(entry-ref (car (get-collection \"blog\")) 'title)"))
        "Hi"))

;; chezstro-pfu.5
(group "env"
  (define (env-site name decls dotenv page)
    (make-project name `(("chezstro.config.ss" . ,(format "((env . ~s))" decls))
                         (".env" . ,dotenv)
                         ("src/pages/index.ss" . ,page))))
  (define decls '((CZ_URL string client public)
                  (CZ_KEY string secret)
                  (CZ_PORT integer (default . 8080))
                  (CZ_DEBUG boolean optional)
                  (CZ_MODE (one-of "dev" "prod") (default . "dev"))))
  (test ".env parsing"
        (parse-dotenv "# comment\nA=1\nexport B = two words # note\nC=\"x\\ny\"\nD='$raw # kept'\n\nnoequals\nE=\r\nF=a=b\n")
        '(("A" . "1") ("B" . "two words") ("C" . "x\ny") ("D" . "$raw # kept") ("E" . "") ("F" . "a=b")))
  (test ".env: comments after quotes, blank values, tabs, BOM, multi-line, last wins"
        (parse-dotenv "\xFEFF;Q=\"quoted\" # c\nS='single' # c\nB= #c\nexport\tT=1\nP=\"-----BEGIN\nline\n-----END\"\nR=\"a\\rb\"\nT=2\n")
        '(("Q" . "quoted") ("S" . "single") ("B" . "") ("P" . "-----BEGIN\nline\n-----END") ("R" . "a\rb") ("T" . "2")))
  (test "typed values, defaults and optional"
        (let ([root (env-site "env-ok" decls "CZ_URL=https://api.example\nCZ_KEY=sk-12345678-secret\nCZ_DEBUG=yes\n"
                              "(format \"~s\" (list (env-get 'CZ_URL) (env-get 'CZ_PORT) (env-get 'CZ_DEBUG) (env-get 'CZ_MODE) (string-length (env-get 'CZ_KEY))))")])
          (build-site root)
          (read-file-string (path-join root "dist" "index.html")))
        "(\"https://api.example\" 8080 #t \"dev\" 18)")
  (test "client variables go to env.js, secrets don't"
        (read-file-string (path-join (path-join tmp "env-ok") "dist" "_chezstro" "env.js"))
        "// Generated by chezstro build from the client variables in (env ...).\nexport const CZ_URL = \"https://api.example\";\n")
  (test "the process environment wins over .env"
        (begin (putenv "CZ_PORT" "9090")
               (let ([root (env-site "env-proc" decls "CZ_URL=u\nCZ_KEY=k\nCZ_PORT=1\n" "(number->string (env-get 'CZ_PORT))")])
                 (build-site root)
                 (let ([r (read-file-string (path-join root "dist" "index.html"))]) (putenv "CZ_PORT" "") r)))
        "9090")
  (test-error "every problem at once"
        (build-site (env-site "env-bad" '((CZ_A string) (CZ_B integer) (CZ_C (one-of "x")) (CZ_D string client secret) (9bad string)) "CZ_B=1.5\nCZ_C=y\n" "\"x\""))
        "environment variables:\n  env: CZ_D can't be both client and secret: client variables are sent to the browser\n  env: 9bad is not a valid variable name\n  CZ_A is not set (string, server secret); set it in the environment or in .env\n  CZ_B is \"1.5\", not integer\n  CZ_C is \"y\", not one of \"x\"")
  (test-error "a bad secret's value isn't shown"
        (build-site (env-site "env-badsecret" '((CZ_N integer secret)) "CZ_N=hunter2hunter2\n" "\"x\""))
        "CZ_N is \"<secret>\", not integer")
  (test-error "a secret written into the site fails the build"
        (build-site (env-site "env-leak" '((CZ_KEY string secret)) "CZ_KEY=sk-12345678-secret\n" "`(p ,(env-get 'CZ_KEY))"))
        "CZ_KEY in index.html")
  (test "false is a value, not unset"
        (let ([root (env-site "env-false" '((CZ_DEBUG boolean optional) (CZ_FLAG boolean client public (default . #t)))
                              "CZ_DEBUG=false\nCZ_FLAG=0\n"
                              "(format \"~s\" (list (env-get 'CZ_DEBUG \"off\") (env-get 'CZ_FLAG #t)))")])
          (build-site root)
          (list (read-file-string (path-join root "dist" "index.html"))
                (contains? (read-file-string (path-join root "dist" "_chezstro" "env.js")) "CZ_FLAG = false")))
        '("(#f #f)" #t))
  (test "only text is secret by default"
        (let ([root (env-site "env-oneof" '((CZ_STAGE (one-of "staging" "production") (default . "production")) (CZ_N integer (default . 12345678)))
                              "" "\"We deploy to production weekly, 12345678 times.\"")])
          (build-site root)
          (contains? (read-file-string (path-join root "dist" "index.html")) "production"))
        #t)
  (test-error "leaks in any text file, escaped or not"
        (build-site (make-project "env-leak2" `(("chezstro.config.ss" . "((env . ((CZ_KEY string secret))))")
                                               (".env" . "CZ_KEY=abc&defghij\n")
                                               ("src/pages/index.ss" . "`(a (@ (href ,(env-get 'CZ_KEY))) \"x\")")
                                               ("src/pages/data.CSV.ss" . "(env-get 'CZ_KEY)"))))
        "CZ_KEY in data.CSV, CZ_KEY in index.html")
  (test-error "leaks escaped the way pages escape them"
        (build-site (make-project "env-leak3" `(("chezstro.config.ss" . "((env . ((CZ_KEY string))))")
                                               (".env" . "CZ_KEY=\"p&ss'word123\"\n")
                                               ("src/pages/index.ss" . "`(p (@ (title ,(env-get 'CZ_KEY))) ,(env-get 'CZ_KEY))"))))
        "CZ_KEY in index.html")
  (test-error ".env: an unclosed quote is an error" (parse-dotenv "A=\"oops\nB=2\n") "A's double quote is never closed")
  (test "a missing variable stops a server from opening the project"
        (guard (c [#t (env-error? c)])
          (open-project (env-site "env-open" '((CZ_REQ string)) "" "\"x\"") #f)
          'opened)
        #t)
  (test-error "undeclared names"
        (build-site (env-site "env-undecl" '((CZ_A string optional)) "" "(env-get 'CZ_NOPE)"))
        "not declared in (env ...)")
  (test "on-demand pages read the project's env"
        (let* ([root (make-project "env-od" `(("chezstro.config.ss" . "((output . server) (env . ((CZ_KEY string secret))))")
                                              (".env" . "CZ_KEY=sk-12345678-secret\n")
                                              ("src/pages/k.ss" . "(number->string (string-length (env-get 'CZ_KEY)))")))]
               [p (build-result-project (build-site root))]
               [route (find (lambda (rt) (string=? (route-file rt) "k.ss")) (project-on-demand p))])
          (response-body (render-on-demand p route '() (make-request "GET" "/k/" "/k/" '() (make-bytevector 0)))))
        "18"))

;; chezstro-ecj
(group "prerendered responses"
  (define (site name page body)
    (make-project name `(("chezstro.config.ss" . "()") (,page . ,body))))
  (test "a 200 response becomes the file's body"
        (let ([root (site "resp-ok" "src/pages/data.json.ss" "(response \"{\\\"a\\\":1}\" 200 (list (cons \"Content-Type\" \"application/json\")))")])
          (build-site root)
          (read-file-string (path-join root "dist" "data.json")))
        "{\"a\":1}")
  (test "a page's response body is its HTML"
        (let ([root (site "resp-page" "src/pages/index.ss" "(response \"<p>hi</p>\")")])
          (build-site root)
          (contains? (read-file-string (path-join root "dist" "index.html")) "<p>hi</p>"))
        #t)
  (test-error "a redirect can't be prerendered"
        (build-site (site "resp-redir" "src/pages/go.ss" "(redirect \"/elsewhere/\")"))
        "status 302, which a prerendered file can't send; render it on demand with (define prerender #f)")
  (test "404.ss may answer with its own status"
        (let ([root (site "resp-404" "src/pages/404.ss" "(response \"<h1>gone</h1>\" 404)")])
          (build-site root)
          (contains? (read-file-string (path-join root "dist" "404.html")) "<h1>gone</h1>"))
        #t)
  (test-error "but another page may not"
        (build-site (site "resp-404b" "src/pages/missing.ss" "(response \"x\" 404)"))
        "status 404")
  (test-error "error pages can't send headers either"
        (build-site (site "resp-404h" "src/pages/404.ss" "(response \"x\" 404 (list (cons \"Cache-Control\" \"no-store\")))"))
        "error pages are always files")
  (test "a bytevector body, and Content-Type in any case"
        (let ([root (site "resp-bv" "src/pages/b.bin.ss" "(response (bytevector 1 2 3) 200 (list (cons \"content-TYPE\" \"application/octet-stream\")))")])
          (build-site root)
          (call-with-port (open-file-input-port (path-join root "dist" "b.bin")) get-bytevector-all))
        #vu8(1 2 3))
  (test-error "headers can't be prerendered"
        (build-site (site "resp-hdr" "src/pages/x.json.ss" "(response \"{}\" 200 (list (cons \"Set-Cookie\" \"a=1\")))"))
        "headers (Set-Cookie)"))

;; chezstro-pfu.7.3
(group "compression"
  (test "accept-encoding"
        (map accepts-gzip? '("gzip" "deflate, gzip;q=0.5" "br" "gzip;q=0" "*" "*, gzip;q=0" "GZIP" " x-gzip " "identity" #f "gzip; q=0.0"))
        '(#t #t #f #f #t #f #t #t #f #f #f))
  (test "compressible types"
        (map (lambda (t) (and (compressible-type? t) #t))
             '("text/html; charset=utf-8" "application/json" "image/svg+xml" "application/activity+json" "image/png" "font/woff2" "application/zip"))
        '(#t #t #t #t #f #f #f))
  (let ([big (string->utf8 (apply string-append (map (lambda (i) (format "<p>row ~a</p>" i)) (iota 300))))]
        [z? (gzip-available?)])
    (define (neg type body extra accept?)
      (let-values ([(b h) (gzip-negotiate type body extra accept? #f)]) (list (eq? b body) h)))
    (test "zlib is there" z? #t)
    (test "gzipped when accepted"
          (let-values ([(b h) (gzip-negotiate "text/html" big '() #t #f)])
            (list (< (bytevector-length b) (quotient (bytevector-length big) 3)) (gunzip-size b) h))
          (list #t (bytevector-length big) '("Vary: Accept-Encoding" "Content-Encoding: gzip")))
    (test "not accepted: Vary only" (neg "text/html" big '() #f) '(#t ("Vary: Accept-Encoding")))
    (test "small bodies stay as they are" (neg "text/html" (string->utf8 "<p>hi</p>") '() #t) '(#t ("Vary: Accept-Encoding")))
    (test "images untouched" (neg "image/png" big '() #t) '(#t ()))
    (test "an encoding already set wins" (neg "text/html" big '("Content-Encoding: br") #t) '(#t ("Content-Encoding: br")))
;; the gzip variant can't share a strong validator; a page's own Vary is kept
    (test "strong ETag weakened when gzipped" (cadr (neg "text/html" big '("ETag: \"v1\"") #t))
          '("ETag: W/\"v1\"" "Vary: Accept-Encoding" "Content-Encoding: gzip"))
    (test "own Vary kept, not doubled" (neg "text/html" big '("Vary: accept-encoding, cookie") #f) '(#t ("Vary: accept-encoding, cookie")))
    (test "a static file too big to cache goes uncompressed"
          (let-values ([(b h) (gzip-negotiate "application/javascript" (make-bytevector (* 9 1024 1024) 97) '() #t "big.js|e")])
            (list (bytevector-length b) h))
          (list (* 9 1024 1024) '("Vary: Accept-Encoding")))
    (test "no-transform respected" (neg "text/html" big '("Cache-Control: no-transform") #t) '(#t ("Cache-Control: no-transform")))
    (test "random bytes don't grow"
          (let ([rnd (make-bytevector 4096)])
            (do ([i 0 (+ i 1)] [x 12345 (mod (+ (* x 1103515245) 12345) 2147483648)]) ((= i 4096)) (bytevector-u8-set! rnd i (mod (quotient x 65536) 256)))
            (neg "text/plain" rnd '() #t))
          '(#t ("Vary: Accept-Encoding")))))

;; chezstro-pfu.7.4
(group "compiled pages"
  (let* ([root (make-project "compiled"
                 '(("chezstro.config.ss" . "((output . server))")
                   ("src/pages/mixed.ss" . "(define a 1)\n(set! a (+ a 1))\n(define b (* a 10))\n(define-component (Tag) `(b ,(number->string b)))\n`(p (Tag) ,url ,(format \"~s\" params))")
                   ("src/pages/ends-in-define.ss" . "(define x 1)")
                   ("src/pages/macro-def.ss" . "(define-syntax def (syntax-rules () [(_ n v) (define n v)]))\n(display \"\")\n(def z 5)\n(number->string z)")
                   ("src/pages/counter.ss" . "(define n 0)\n(set! n (+ n 1))\n(number->string n)")
                   ("src/components/site.ss" . "(define visits 0)\n(define site-title \"Site\")\n(define (title-of) site-title)")
                   ("src/pages/visit.ss" . "(set! visits (+ visits 1))\n(number->string visits)")
                   ("src/pages/own-url.ss" . "(define url (string-append \"https://ex.com\" url))\nurl")
                   ("src/pages/own-props.ss" . "(define props (if (null? props) \"default\" props))\nprops")
                   ("src/pages/last-begin.ss" . "(begin (define url (string-append \"https://ex.com\" url)) url)")
                   ("src/pages/record-reuse.ss" . "(define t (title-of))\n(define-record-type title (fields of))\nt")
                   ("src/pages/early-use.ss" . "(define t (title-of))\n(define (title-of) \"mine\")\nt")
                   ("src/pages/static/[id].ss" . "(define prerender #t)\n(define (get-static-paths) (list (static-path '((id . \"a\"))) (static-path '((id . \"b\")))))\n(define label (string-upcase (param 'id)))\nlabel")))]
         [r (build-site root)]
         [p (build-result-project r)])
    (define (go file)
      (let ([route (find (lambda (rt) (string=? (route-file rt) file)) (project-on-demand p))])
        (response-body (render-on-demand p route '((k . "v")) (make-request "GET" "/x/" "/x/" '() (make-bytevector 0))))))
    (test "expressions before definitions" (contains? (go "mixed.ss") "<p><b>20</b>/x/((k . \"v\"))</p>") #t)
    (test "a page ending in a definition" (go "ends-in-define.ss") "")
    (test "macro definitions fall back" (go "macro-def.ss") "5")
    (test "nothing carries over between requests" (list (go "counter.ss") (go "counter.ss")) '("1" "1"))
    (test "set! of a component variable stays per render" (list (go "visit.ss") (go "visit.ss") (go "visit.ss")) '("1" "1" "1"))
    (test "redefining url reads the old url" (go "own-url.ss") "https://ex.com/x/")
    (test "redefining props reads the old props" (go "own-props.ss") "default")
    (test "using a component before redefining it" (go "early-use.ss") "Site")
    (test "a last begin that redefines url" (go "last-begin.ss") "https://ex.com/x/")
    (test "a record accessor reusing a component name" (go "record-reuse.ss") "Site")
    (test "static paths use one compiled page" (map (lambda (id) (read-file-string (path-join root "dist/static" id "index.html"))) '("a" "b"))
          '("A" "B"))
    (test "no slowdown over many renders"
          (let ([t (real-time)])
            (do ([i 0 (+ i 1)]) ((= i 600)) (go "counter.ss"))
            (< (- (real-time) t) 8000))
          #t)))

;; chezstro-r4d.8: every link target is inside tests/.tmp
(group "symlinks"
  (let* ([base (path-join tmp "links")]
         [victim (path-join base "victim")]
         [t (path-join base "tpl")])
    (remove-tree base)
    (write-file-string (path-join victim "keep.txt") "important")
    (write-file-string (path-join t "src/pages/index.ss") "\"x\"")
    (write-file-string (path-join base "secret.txt") "TOP SECRET")
    (system (format "ln -s ../victim ~a && ln -s ../secret.txt ~a"
                    (path-join t "dirlink") (path-join t "public_key")))
    (let-values ([(files links) (directory-walk/no-links t)])
      (test "walk skips links" (list files links) '(("src/pages/index.ss") ("dirlink" "public_key"))))
    (test "template copies no links" (map car (plan-project t '((title . "T") (template . "t") (no-ai . #t))))
          '("src/pages/index.ss" ".gitignore" "README.md"))
    (remove-tree t)
    (test "remove-tree deletes links, not their targets"
          (list (file-exists? t) (read-file-string (path-join victim "keep.txt")) (read-file-string (path-join base "secret.txt")))
          '(#f "important" "TOP SECRET"))
    (remove-tree base)))

;; ------------------------------------------------------------ deploy
;; chezstro-r4d.5
(group "deploy"
  (test "targets" (map deploy-targets '(#f netlify "vercel" (cloudflare "vercel"))) '(() (netlify) (vercel) (cloudflare vercel)))
  (test-error "unknown target" (deploy-targets 'heroku) "unknown deploy target")
  (test "netlify params" (host-pattern "/blog/[slug]/" 'netlify #t) "/blog/:slug/")
  (test "netlify splat" (list (host-pattern "/a/[...r]" 'netlify #t) (host-pattern "/b/[...r]" 'netlify #f)) '("/a/*" "/b/:splat"))
  (test "vercel splat" (host-pattern "/a/[...r]" 'vercel #t) "/a/:r*")
  (test "literal encoded, query kept" (host-pattern "/caf\x00e9; x/?q=a b#h" 'netlify #f) "/caf%C3%A9%20x/?q=a b#h")
  (test "external kept" (host-pattern "https://x.dev/[a]" 'netlify #f) "https://x.dev/[a]")
  (let* ([rs (parse-redirects '(("/old" . "/new/") ("/p/[s]" . ((destination . "/q/[s]") (status . 308)))))]
         [none (lambda (name) #f)]
         [files (deploy-files '(netlify) rs "/docs/" 'directory none)])
    (test "netlify files" (map car files) '("_redirects" "_headers"))
    (test "forced, base-prefixed, both slash forms"
          (cdr (assoc "_redirects" files))
          "# chezstro: generated from the redirects in chezstro.config.ss\n/docs/old /docs/new/ 301!\n/docs/old/ /docs/new/ 301!\n/docs/p/:s /docs/q/:s 308!\n/docs/p/:s/ /docs/q/:s 308!\n")
    (test "headers under base" (and (string-contains (cdr (assoc "_headers" files)) "/docs/_assets/*\n  Cache-Control: public, max-age=31536000, immutable") #t) #t)
    (test "cloudflare is not forced"
          (and (string-contains (cdr (assoc "_redirects" (deploy-files '(cloudflare) rs "/" 'directory none))) "/old /new/ 301\n") #t) #t)
    (test "user rules first"
          (substring (cdr (assoc "_redirects" (deploy-files '(netlify) rs "/" 'directory (lambda (n) (and (string=? n "_redirects") "/mine /x 302"))))) 0 12)
          "/mine /x 302")
    (test "vercel" (cdr (assoc "vercel.json" (deploy-files '(vercel) (list (car rs)) "/" 'file none)))
          "{\"redirects\":[{\"source\":\"/old\",\"destination\":\"/new/\",\"statusCode\":301},{\"source\":\"/old/\",\"destination\":\"/new/\",\"statusCode\":301}],\"headers\":[{\"source\":\"/_assets/(.*)\",\"headers\":[{\"key\":\"Cache-Control\",\"value\":\"public, max-age=31536000, immutable\"}]}],\"cleanUrls\":true}\n")
    (test-error "vercel.json in public" (deploy-files '(vercel) rs "/" 'directory (lambda (n) "{}")) "public/vercel.json exists")
    (test-error "one _redirects" (deploy-files '(netlify cloudflare) rs "/" 'directory none) "deploy to one of them"))
  (test-error "on-demand pages can't deploy statically"
    (build-site (make-project "deploy-ssr" '(("chezstro.config.ss" . "((deploy . netlify))") ("src/pages/x.ss" . "(define prerender #f) \"x\""))))
    "serves files only")
  (let ([r (build-site (make-project "deploy-ok" '(("chezstro.config.ss" . "((deploy . (netlify vercel)) (redirects . ((\"/a\" . \"/\"))))") ("src/pages/index.ss" . "\"x\""))))])
    (test "written to dist" (map (lambda (f) (file-exists? (path-join (build-result-out-dir r) f))) '("_redirects" "_headers" "vercel.json")) '(#t #t #t))))

;; ------------------------------------------------------------ standalone
;; chezstro-r4d.6
(group "standalone"
  (let* ([root (make-project "standalone"
                 '(("chezstro.config.ss" . "((adapter . standalone) (integrations . (\"plugins/x.ss\")))")
                   ("plugins/x.ss" . "(integration \"x\")")
                   ("src/pages/index.ss" . "(define prerender #f) \"x\"")
                   ("src/pages/.secret.ss" . "\"hidden\"")))]
         [out (build-result-out-dir (build-site root))]
         [b (path-join out "_server")])
    (test "bundle files"
          (map (lambda (f) (file-exists? (path-join b f)))
               '("run" "entry.ss" "lib/chezstro/server.sls" "lib/chezstro/build.sls" "project/chezstro.config.ss"
                 "project/src/pages/index.ss" "project/src/pages/.secret.ss" "project/plugins/x.ss"))
          '(#t #t #t #t #t #t #f #t))
    (test "every library is bundled"
          (sort string<? (filter (lambda (f) (string-suffix? ".sls" f)) (directory-list (path-join b "lib/chezstro"))))
          (sort string<? (filter (lambda (f) (string-suffix? ".sls" f)) (directory-list "lib/chezstro"))))
    (test "run is executable" (and (memv (bitwise-and (get-mode (path-join b "run")) #o100) '(#o100)) #t) #t)
    (test "_server is never served"
          (map (lambda (p) (car (resolve-request-path out p "/"))) '("/_server/run" "/_SERVER/entry.ss" "/_server/" "/_server" "/_serverx"))
          '(not-found not-found not-found not-found not-found)))
  (test "no bundle without the adapter"
        (file-exists? (path-join (build-result-out-dir (build-site (make-project "no-adapter" '(("src/pages/index.ss" . "\"x\""))))) "_server"))
        #f)
  (test-error "unknown adapter"
    (build-site (make-project "bad-adapter" '(("chezstro.config.ss" . "((adapter . node))") ("src/pages/index.ss" . "\"x\""))))
    "unknown adapter")
  (test-error "adapter + deploy"
    (build-site (make-project "adapter-deploy" '(("chezstro.config.ss" . "((adapter . standalone) (deploy . netlify))") ("src/pages/index.ss" . "\"x\""))))
    "can't be combined with deploy")
  (let-values ([(h p) (listen-address '("--host" "::" "--port=8080"))]) (test "args" (list h p) '("::" 8080)))
  (let-values ([(h p) (listen-address '("--host" "localhost"))]) (test "localhost" h "127.0.0.1"))
  (test-error "bad port" (listen-address '("--port" "http")) "port must be a number")
  (test "ip literals" (map ip-literal? '("0.0.0.0" "::" "fe80::1" "myhost" "")) '(#t #t #t #f #f)))

;; ------------------------------------------------------------ templates
;; chezstro-r4d.1
(group "templates"
  (for-each
    (lambda (t)
      (let-values ([(problems pages) (check-site (path-join "templates" (car t)))])
        (test (string-append (car t) " builds and checks clean")
              (list (map problem-message problems) pages)
              (list '() (cdr t)))))
    '(("basics" . 2) ("minimal" . 1) ("docs" . 6) ("ssr" . 2))))

;; ------------------------------------------------------------ scaffold
;; chezstro-r4d.2
(group "scaffold"
  (test "user/repo" (parse-git-spec "ada/site") '("https://github.com/ada/site.git" #f #f))
  (test "sub dir + ref" (parse-git-spec "ada/mono/sites/blog#v2") '("https://github.com/ada/mono.git" "v2" "sites/blog"))
  (test "gitlab" (parse-git-spec "gitlab:ada/site") '("https://gitlab.com/ada/site.git" #f #f))
  (test "url + ref" (parse-git-spec "https://git.example.org/x.git#main") '("https://git.example.org/x.git" "main" #f))
  (test "file url" (parse-git-spec "file:///srv/t") '("file:///srv/t" #f #f))
  (test "relative path is not git" (parse-git-spec "./a/b") #f)
  (test "bare name is not git" (parse-git-spec "basics") #f)
  (test "no .. in sub dir" (parse-git-spec "ada/site/../../etc") #f)
  (test "no shell chars" (parse-git-spec "ada/site;rm") #f)
  (test "title from dir" (map title-from-dir '("my-cool_site" "a/b/blog/" "x")) '("My cool site" "Blog" "X"))
  (test "set title keeps the rest"
        (set-config-title ";; c\n((title . \"Old \\\"q\\\"\") (base . \"/\"))" "New \"t\"")
        ";; c\n((title . \"New \\\"t\\\"\") (base . \"/\"))")
  (test "no title" (set-config-title "((base . \"/\"))" "x") #f)
  (test "shell-quote" (shell-quote "it's") "'it'\\''s'")
  (let ([root (make-project "tpl"
                '(("chezstro.config.ss" . ";; keep me\n((title . \"T\"))")
                  ("src/pages/index.ss" . "\"x\"")
                  ("README.md" . "mine")
                  ("dist/index.html" . "old") (".chezstro-cache/x" . "c") (".git/HEAD" . "h")
                  (".env" . "SECRET=1") (".gitignore" . "dist/") ("src/.DS_Store" . "")))])
    (test "template files skip output, caches, VCS and dotfiles"
          (sort string<? (template-files root))
          '(".gitignore" "README.md" "chezstro.config.ss" "src/pages/index.ss"))
    (let ([plan (plan-project root '((title . "Site") (template . "t") (no-ai . #f)))])
      (test "plan" (map (lambda (i) (list (car i) (cadr i))) plan)
            '((".gitignore" copy) ("README.md" copy) ("chezstro.config.ss" write) ("src/pages/index.ss" copy) ("AGENTS.md" write)))
      (test "config personalised" (caddr (assoc "chezstro.config.ss" plan)) ";; keep me\n((title . \"Site\"))")
      (let ([dest (path-join tmp "tpl-out")])
        (remove-tree dest)
        (apply-plan! dest plan)
        (test "applied" (map (lambda (f) (file-exists? (path-join dest f))) '("AGENTS.md" "README.md" ".env" "dist")) '(#t #t #f #f))))
    (test "no-ai, generated README"
          (map car (plan-project (make-project "tpl2" '(("src/pages/index.ss" . "1")))
                                 '((title . "S") (template . "t") (no-ai . #t))))
          '("src/pages/index.ss" ".gitignore" "README.md")))
  (for-each (lambda (t) (test (string-append "builtin " (car t)) (file-directory? (builtin-template-dir "." (car t))) #t))
            builtin-templates)
  ;; chezstro-r4d.3
  (let ([edit (lambda (text key items)
                (let-values ([(t added) (config-add-items text key items)]) (list t added)))])
    (test "append to dotted list, parens in comments and strings ignored"
          (edit ";; (x\n((title . \"a ) b\") ; )\n (integrations . (\"x.ss\" #| ) |#)))\n" 'integrations '("sitemap"))
          '(";; (x\n((title . \"a ) b\") ; )\n (integrations . (\"x.ss\" \"sitemap\" #| ) |#)))\n" ("sitemap")))
    (test "undotted list" (edit "((integrations \"a\"))" 'integrations '("b")) '("((integrations \"a\" \"b\"))" ("b")))
    (test "empty list" (edit "((integrations . ()))" 'integrations '("b")) '("((integrations . (\"b\")))" ("b")))
    (test "new key" (edit "((base . \"/\"))\n" 'integrations '("sitemap")) '("((base . \"/\")\n (integrations . (\"sitemap\")))\n" ("sitemap")))
    (test "empty alist" (edit "()" 'integrations '("s")) '("((integrations . (\"s\")))" ("s")))
    (test "blank file" (edit "" 'integrations '("s")) '("((integrations . (\"s\")))\n" ("s")))
    (test "idempotent" (edit "((integrations . (\"s\")))" 'integrations '("s")) '("((integrations . (\"s\")))" ()))
    (test "alist items match on car"
          (cadr (edit "((import-map . ((\"react\" . \"https://mine/react.js\"))))" 'import-map
                      '(("react" . "x") ("react-dom/client" . "y"))))
          '(("react-dom/client" . "y")))
    (test "key prefix doesn't match" (car (edit "((integrations-x . (1)))" 'integrations '("s")))
          "((integrations-x . (1))\n (integrations . (\"s\")))")
    (test-error "non-list value" (edit "((integrations . \"s\"))" 'integrations '("x")) "must be a list")
    ;; chezstro-r4d.8: review regressions (these hung or edited dead config)
    (test "bracket entry" (edit "((title . \"x\")\n [integrations])" 'integrations '("sitemap"))
          '("((title . \"x\")\n [integrations \"sitemap\"])" ("sitemap")))
    (test "bracket entry with items" (car (edit "((title . \"x\") [import-map (\"vue\" . \"v\")])" 'import-map '(("react" . "r"))))
          "((title . \"x\") [import-map (\"vue\" . \"v\")\n               (\"react\" . \"r\")])")
    (test "#; datum comment is skipped"
          (car (edit "((title . \"x\")\n #;\n (import-map (\"vue\" . \"2\"))\n (import-map (\"vue\" . \"3\")))" 'import-map '(("react" . "r"))))
          "((title . \"x\")\n #;\n (import-map (\"vue\" . \"2\"))\n (import-map (\"vue\" . \"3\")\n               (\"react\" . \"r\")))")
    (test "nested block comment"
          (car (edit "((a . 1) #| x #| (integrations \"no\") |# (integrations) |# (integrations \"yes\"))" 'integrations '("s")))
          "((a . 1) #| x #| (integrations \"no\") |# (integrations) |# (integrations \"yes\" \"s\"))")
    (test "|sym| with a paren" (car (edit "((title . |a)b|) (integrations \"x\"))" 'integrations '("s")))
          "((title . |a)b|) (integrations \"x\" \"s\"))")
    (test "empty dotted list keeps its parens" (car (edit "((integrations . [ ]))" 'integrations '("s"))) "((integrations . [\"s\" ]))")
    (test "bare key" (car (edit "((integrations))" 'integrations '("s"))) "((integrations \"s\"))")
    (test-error "two data" (edit "((a . 1)) ((b . 2))" 'integrations '("s")) "one alist")
    ;; chezstro-r4d.9
    (test "comment-only config keeps its comments" (edit ";; my site\n#| later |#" 'integrations '("s"))
          '(";; my site\n#| later |#\n((integrations . (\"s\")))\n" ("s"))))
  (let ([root (make-project "addp" '(("chezstro.config.ss" . "((site . \"https://x.dev\"))") ("src/integrations/l.ss" . "1")))])
    (let-values ([(what key added) (add-integration root "src/integrations/l.ss")])
      (test "add local integration" (list key added) '(integrations ("src/integrations/l.ss"))))
    (add-integration root "sitemap")
    (test "config still reads" (read (open-input-string (read-file-string (path-join root "chezstro.config.ss"))))
          '((site . "https://x.dev") (integrations . ("src/integrations/l.ss" "sitemap"))))
    (test-error "unknown addition" (add-integration root "bogus") "don't know how to add")
    (test-error "missing file" (add-integration root "src/nope.ss") "not found")))

;; chezstro-hm4
(group "island runtime"
  ;; chezstro-wy2
  (test "the toolbar's audit has Astro's rules, chezstro's own, and the island timings"
        (list (length (filter (lambda (code) (contains? dev-toolbar-js (string-append "'" code "'")))
                              '("a11y-accesskey" "a11y-aria-activedescendant-has-tabindex" "a11y-aria-attributes" "a11y-autofocus"
                                "a11y-distracting-elements" "a11y-hidden" "a11y-img-redundant-alt" "a11y-incorrect-aria-attribute-type"
                                "a11y-invalid-href" "a11y-invalid-label" "a11y-media-has-caption" "a11y-misplaced-scope"
                                "a11y-missing-attribute" "a11y-missing-content" "a11y-no-redundant-roles"
                                "a11y-no-interactive-element-to-noninteractive-role" "a11y-no-noninteractive-element-to-interactive-role"
                                "a11y-no-noninteractive-tabindex" "a11y-positive-tabindex" "a11y-role-has-required-aria-props"
                                "a11y-structure" "a11y-unknown-aria-attribute" "a11y-unknown-role"
                                "perf-use-image-component" "perf-use-loading-lazy" "perf-use-loading-eager" "perf-use-videos"
                                "perf-slow-component-server-render" "perf-slow-component-client-hydration")))
              (contains? islands-runtime-js "setAttribute('client-render-time'"))
        '(29 #t))
  ;; chezstro-ydf
  (test "the toolbar finds an island (display:contents, no box) by its contents"
        (map (lambda (s) (contains? dev-toolbar-js s))
             '("range.selectNodeContents(el)" "const r = boxOf(el);   // chezstro-ydf: scrollIntoView" "el.scrollIntoView("))
        '(#t #t #f))
  ;; chezstro-2yc
  (test "Node finds /_chezstro/ modules in the rendering project (its folder), not above the importing file"
        (list (contains? island-ssr-script "new URL('.chezstro-cache/ssr/_chezstro/', pathToFileURL(process.cwd() + '/'))")
              (contains? island-ssr-script "new URL('..', dir)"))
        '(#t #f))
  (test "an island that leaves the page is unmounted, unless it comes back in the same swap (persist)"
        (map (lambda (s) (contains? islands-runtime-js s))
             '("disconnectedCallback()" "queueMicrotask(() => { if (!this.isConnected) this.teardown(); })" "this.unmount?.()"))
        '(#t #t #t)))

;; chezstro-88b.1
;; ------------------------------------------------------------ scheme islands
(group "scheme islands"
  ;; a chez-wasm install laid out as its preview archive is
  (define (fake-chez-wasm name . leave-out)
    (let ([prefix (path-join (current-directory) tmp name)])
      (for-each (lambda (f) (unless (member f leave-out) (write-file-string (path-join prefix f) (string-append "fake " f))))
                '("bin/chez-wasm" "share/chez-wasm/kernel.wasm" "share/chez-wasm/petite.boot" "share/chez-wasm/scheme.boot"
                  "share/chez-wasm/runtime.js" "share/chez-wasm/ffi.ss"))
      prefix))
  (define (with-chez-wasm prefix thunk)
    (let ([old (getenv "CHEZSTRO_CHEZ_WASM")])
      (dynamic-wind (lambda () (putenv "CHEZSTRO_CHEZ_WASM" prefix)) thunk
                    (lambda () (putenv "CHEZSTRO_CHEZ_WASM" (or old ""))))))
  (let ([prefix (fake-chez-wasm "cw-full")])
    (test "CHEZSTRO_CHEZ_WASM names the install" (with-chez-wasm prefix chez-wasm-home) prefix)
    (test "info shows it" (with-chez-wasm prefix chez-wasm-describe) prefix)
    (test "the runtime goes out under hashed names"
          (with-chez-wasm prefix
            (lambda ()
              (let* ([out (path-join tmp "cw-out")] [names (emit-scheme-runtime! out (chez-wasm-home))])
                (list (map car names)
                      (for-all (lambda (n) (and (file-exists? (path-join out "_chezstro" "scheme" (cdr n)))
                                                (= (string-length (cdr n)) (+ (string-length (car n)) 11))))
                               names)
                      (read-file-string (path-join out "_chezstro" "scheme" (cdr (assoc "runtime.js" names))))))))
          '(("kernel.wasm" "petite.boot" "runtime.js") #t "fake share/chez-wasm/runtime.js"))
    (test "the hash follows the content"
          (let ([f (path-join tmp "cw-fp")])
            (write-file-string f "one") (let ([a (file-fingerprint f)])
              (write-file-string f "two!") (list (string=? a (file-fingerprint f)) a)))
          '(#f "7692c3ad35")))
  (let ([prefix (fake-chez-wasm "cw-part" "share/chez-wasm/petite.boot")])
    (test "an install missing a file doesn't count" (with-chez-wasm prefix chez-wasm-home) #f)
    (test "info says what's missing" (contains? (with-chez-wasm prefix chez-wasm-describe) "has no share/chez-wasm/petite.boot") #t)
    (test-error "a Scheme island without chez-wasm says how to get it"
                (with-chez-wasm prefix (lambda () (require-chez-wasm "Counter")))
                "Counter is a Scheme island, which the browser runs with chez-wasm"))
;; chezstro-88b.2
  (let ()
  ;; a fake CLI: (compile-file "src" "out") copies src to out, counts its
  ;; runs, and fails like Chez for a source with BAD in it
  (define cli-prefix
    (let ([prefix (fake-chez-wasm "cw-cli")])
      (write-file-string (path-join prefix "bin" "chez-wasm")
        (string-append "#!/bin/sh\nfor a; do e=$a; done\n"
                       "src=$(printf '%s' \"$e\" | sed 's/^(compile-file \"\\([^\"]*\\)\".*/\\1/')\n"
                       "out=$(printf '%s' \"$e\" | sed 's/.*\" \"\\([^\"]*\\)\")$/\\1/')\n"
                       "echo run >> \"$(dirname \"$0\")/runs\"\n"
                       "echo \"compiling $src with output to $out\"\n"
                       "if grep -q BAD \"$src\" $(sed -n 's/.*(include \"\\([^\"]*\\)\").*/\\1/p' \"$src\"); then echo 'Exception in read: unexpected end-of-file reading list'; exit 1; fi\n"
                       "cp \"$src\" \"$out\"\n"))
      (chmod (path-join prefix "bin" "chez-wasm") #o755)
      prefix))
  (define (runs) (let ([f (path-join cli-prefix "bin" "runs")]) (if (file-exists? f) (length (string-split (string-trim (read-file-string f)) #\newline)) 0)))
  (define (in-project root thunk)
    (with-chez-wasm cli-prefix (lambda () (parameterize ([current-root root]) (reset-scheme-islands!) (thunk)))))
  (let ([root (make-project "si-parts" '(("src/islands/R.ss" . "(define (render props) '(p \"r\"))")
                                         ("src/islands/M.ss" . "(define mount (lambda (root props) #f))")
                                         ("src/islands/N.ss" . "(define (other) 1)")
                                         ("src/islands/U.ss" . "(define (render props)")))])
    (parameterize ([current-root root])
      (test "an island may render, mount or both"
            (map (lambda (n) (call-with-values (lambda () (scheme-island-parts (scheme-island-source n))) list)) '("R" "M"))
            '((#t #f) (#f #t)))
      (test "no source is #f" (scheme-island-source "Nope") #f)
      (test-error "one with neither is an error" (scheme-island-parts (scheme-island-source "N")) "src/islands/N.ss defines neither render nor mount")
      (test-error "one that doesn't read names its file" (scheme-island-parts (scheme-island-source "U")) "src/islands/U.ss:")))
  (let ([root (make-project "si-compile" '(("src/islands/Counter.ss" . "(define (render props) '(p \"one\"))")))])
    (define (compile) (in-project root (lambda () (compile-scheme-island "Counter"))))
    (let* ([before (runs)] [f (compile)] [text (read-file-string f)])
      (test "an island compiles wrapped: its definitions are its own, render registered"
            (list (contains? text (format "(include ~s)" (path-join (current-directory) root "src/islands/Counter.ss")))
                  (contains? text "(chezstro-island-define! \"Counter\" render #f)")
                  (contains? (path-last f) "Counter.") (- (runs) before))
            (list #t #t #t 1))
      (test "a second build uses the cache" (begin (compile) (- (runs) before)) 1)
      (write-file-string (path-join root "src/islands/Counter.ss") "(define (render props) '(p \"two\"))")
      (let ([g (compile)])
        (test "a change compiles anew and drops the old module" (list (string=? f g) (file-exists? f) (file-exists? g) (- (runs) before))
              (list #f #f #t 2))))
    (write-file-string (path-join root "src/islands/Counter.ss") "(define (render props) 'BAD)")
    (test-error "a compile error says what chez-wasm said" (compile) "Exception in read: unexpected end-of-file")
    (test "and adds no module (the last good one stays)" (length (filter (lambda (f) (string-suffix? ".pb" f)) (directory-list (path-join root ".chezstro-cache/scheme-islands")))) 1)
    (test "nor leaves its scratch files" (filter (lambda (f) (not (string-suffix? ".pb" f))) (directory-list (path-join root ".chezstro-cache/scheme-islands"))) '())   ; chezstro-88b.5
    (test "the runtime: ffi.ss and chezstro's registry"
          (let ([text (read-file-string (in-project root compile-scheme-support))])
            (list (contains? text (format "(include ~s)" (path-join cli-prefix "share/chez-wasm/ffi.ss")))
                  (contains? text "(define (chezstro-hydrate! uid)")))
          '(#t #t)))
  (test "the browser writes HTML as the server does"
        (let ([env (copy-environment (scheme-environment) #t)])
          (eval '(define (js-global) 0) env) (eval '(define (js-get o n) 0) env)
          (for-each (lambda (f) (eval f env)) browser-forms)
          (let ([nodes '((p (@ (class "x" "y") (hidden #t) (gone #f) (title "a\"b<")) "1<2 & 3" (br) (*raw* "<i>r</i>") 42 #\<)
                         (ul (li "a") (li (@ (data-n 7) (class ("" "a" #f ""))) sym)) (script "a<b") (style "p>i{}") (*comment* "c") ((b "x") (i "y")) "t")])
            (map (lambda (n) (string=? ((eval 'sxml->html env) n) (sxml->html n))) nodes)))
        '(#t #t #t #t #t #t #t))
;; chezstro-88b.3
  (let ([root (make-project "si-ssr" '(("src/islands/Counter.ss" . ";; a counter\n(define (helper n) (* n 2))\n(define (render props) `(p (@ (class \"c\")) ,(helper (prop props 'start 0))))\n(define (mount root props) (dom-on root \"click\" (lambda (e) e)))")
                                       ("src/islands/Only.ss" . "(define (mount root props) #f)")
                                       ("src/islands/Boom.ss" . "(define (render props) (car props))")))])
    (define (page x) (in-project root (lambda () (sxml->html (expand-sxml x)))))
    (define (page/no-chez-wasm x) (parameterize ([current-root root]) (with-chez-wasm "/nope" (lambda () (sxml->html (expand-sxml x))))))
    (test "the server renders a Scheme island; the browser gets its props as Scheme data"
          (page '(island (@ (component "Counter") (framework "scheme") (client "visible") (props ((start . 5) (label . "a\"b"))))))
          "<chez-island component=\"Counter\" client=\"visible\" framework=\"scheme\" ssr=\"\" props=\"{}\" scheme-props=\"((start . 5) (label . &quot;a\\&quot;b&quot;))\"><p class=\"c\">10</p></chez-island>")
    (test "with no client it's HTML only, and needs no chez-wasm"
          (page/no-chez-wasm '(div (island (@ (component "Counter") (framework scheme) (props ((start . 1)))))))
          "<div><p class=\"c\">2</p></div>")
    (test "client only: the browser renders it"
          (page '(island (@ (component "Counter") (framework "scheme") (client "only"))))
          "<chez-island component=\"Counter\" client=\"only\" framework=\"scheme\" props=\"{}\" scheme-props=\"()\"></chez-island>")
    (test "an island without render shows the island's children until it mounts"
          (page '(island (@ (component "Only") (framework "scheme") (client "load")) (p "loading")))
          "<chez-island component=\"Only\" client=\"load\" framework=\"scheme\" props=\"{}\" scheme-props=\"()\"><p>loading</p></chez-island>")
    (test "its definitions don't leak to other islands or pages"
          (in-project root (lambda () (eval '(top-level-bound? 'helper) (interaction-environment))))
          #f)
    (test-error "an HTML-only island needs render"
                (page '(island (@ (component "Only") (framework "scheme")))) "src/islands/Only.ss doesn't define render")
    (test-error "a hydrated island needs chez-wasm"
                (page/no-chez-wasm '(island (@ (component "Counter") (framework "scheme") (client "load")))) "island Counter is a Scheme island")
    (test "a page rendered per request uses what the build compiled: no chez-wasm needed"   ; chezstro-88b.5
          (parameterize ([current-request 'a-request])
            (contains? (page/no-chez-wasm '(island (@ (component "Counter") (framework "scheme") (client "load")))) "<p class=\"c\">0</p>"))
          #t)
    (test-error "a render error names the island" (page '(island (@ (component "Boom") (framework "scheme"))))
                "island Boom (src/islands/Boom.ss): render failed")
    (test "an HTML-only island's props are only for its render: any value"   ; chezstro-88b.5
          (page `(island (@ (component "Counter") (framework "scheme") (props ((start . 2) (f . ,car))))))
          "<p class=\"c\">4</p>")
    (test-error "props must be Scheme data" (page `(island (@ (component "Counter") (framework "scheme") (client "load") (props ((f . ,car))))))
                "a Scheme island's props are a list of Scheme data")
    (test-error "a missing island says which file" (page '(island (@ (component "Gone") (framework "scheme"))))
                "no src/islands/Gone.ss"))
;; chezstro-88b.4
  (let ()
    (define counter '("src/islands/Counter.ss" . "(define (render props) '(p \"c\"))\n(define (mount root props) #f)"))
    (define (build files page . config)
      (let ([root (make-project (car page) (append (list (cons "src/pages/index.ss" (cdr page)))
                                                   (if (pair? config) (list (cons "chezstro.config.ss" (car config))) '())
                                                   files))])
        (with-chez-wasm cli-prefix (lambda () (build-site root)))
        root))
    (define (out root f) (let ([p (path-join root "dist" f)]) (and (file-exists? p) (read-file-string p))))
    (define (dist root dir) (let ([d (path-join root "dist" dir)]) (if (file-directory? d) (sort string<? (directory-list d)) '())))
    (define hydrated "`(html (head) (body (island (@ (component \"Counter\") (framework \"scheme\") (client \"load\")))))")
    (let ([root (build (list counter '("src/islands/lib/util.ss" . "(define x 1)") '("src/pages/plain.ss" . "`(html (head) (body (p \"x\")))"))
                       (cons "si-build" hydrated) "((csp . #t))")])
      (test "the island goes out compiled, its source doesn't"
            (map (lambda (f) (cond [(string-suffix? ".pb" f) "Counter.<hash>.pb"] [else f])) (dist root "_islands"))
            '("Counter.<hash>.pb" "Counter.js"))
      (test "its module's default export is the compiled module's URL"
            (let ([pb (car (filter (lambda (f) (string-suffix? ".pb" f)) (dist root "_islands")))])
              (string=? (out root "_islands/Counter.js") (format "export default new URL('./~a', import.meta.url).href;\n" pb)))
            #t)
      (test "the runtime goes with it, under hashed names"
            (map (lambda (f) (car (string-split f #\.))) (dist root "_chezstro/scheme"))
            '("chezstro" "kernel" "petite" "runtime"))
      (test "the adapter boots those files"
            (let ([js (out root "_chezstro/frameworks/scheme.js")])
              (for-all (lambda (f) (contains? js (string-append "'../scheme/" f "'"))) (dist root "_chezstro/scheme")))
            #t)
      (test "a page hydrating a Scheme island allows WebAssembly" (contains? (out root "index.html") "script-src 'self' 'wasm-unsafe-eval'") #t)
      (test "a page without one doesn't" (contains? (out root "plain/index.html") "wasm-unsafe-eval") #f))
    (let ([root (build (list counter '("src/pages/two.ss" . "`(html (head) (body (p \"x\")))"))
                       (cons "si-router" "`(html (head (ViewTransitions (@ (router #t)))) (body (p \"x\")))") "((csp . #t))")])
      ;; chezstro-88b.5: under a policy the router loads each page whole, with its own
      (test "the client router doesn't need it on other pages"
            (list (contains? (out root "index.html") "wasm-unsafe-eval") (contains? (out root "two/index.html") "wasm-unsafe-eval"))
            '(#f #f)))
    (let ([root (make-project "si-static" (list counter (cons "src/pages/index.ss" "`(p (island (@ (component \"Counter\") (framework \"scheme\"))))")))])
      (with-chez-wasm "/nope" (lambda () (build-site root)))
      (test "a site with HTML-only Scheme islands builds without chez-wasm"
            (list (out root "index.html") (dist root "_chezstro") (dist root "_islands"))
            '("<p><p>c</p></p>" () ())))
    (test-error "an island with both a .js and a .ss source says to keep one"
                (build (list counter '("src/islands/Counter.js" . "export default () => {}")) (cons "si-both" hydrated))
                "island Counter has more than one source: Counter.ss and Counter.js")
;; chezstro-88b.5
    (test-error "pages rendered on demand need chez-wasm at build time: any island may hydrate there"
                (let ([root (make-project "si-od" (list counter (cons "src/pages/index.ss" "(define prerender #f)\n`(p \"x\")")))])
                  (with-chez-wasm "/nope" (lambda () (build-site root))))
                "src/islands/Counter.ss (pages rendered on demand may hydrate it) is a Scheme island")
    (let ([root (make-project "si-names" (list counter '("src/islands/lib/Deep.ss" . "(define (render p) 1)")))])
      (parameterize ([current-root root])
        (test "only the exact name of a file at the top of src/islands/ is an island"
              (map (lambda (n) (and (scheme-island-source n) #t)) '("Counter" "counter" "lib/Deep" "../islands/Counter"))
              '(#t #f #f #f))))
    (let ([root (make-project "si-iso" '(("src/islands/Evil.ss" . "(define (render p) (prop p 'x))\n(set! prop (lambda args \"HIJACKED\"))")
                                         ("src/islands/Good.ss" . "(define (render p) (prop p 'x \"real\"))")))])
      (test "an island's set! doesn't reach another island"
            (in-project root (lambda () (list (render-scheme-island "Evil" '()) (render-scheme-island "Good" '()))))
            '("HIJACKED" "real")))
    (let ([root (make-project "si-named-chezstro" '(("src/islands/chezstro.ss" . "(define (render p) 1)")))])
      (test "an island named chezstro and the runtime keep their own modules"
            (in-project root (lambda () (let ([a (compile-scheme-island "chezstro")] [b (compile-scheme-support)])
                                          (reset-scheme-islands!)
                                          (let ([a2 (compile-scheme-island "chezstro")] [b2 (compile-scheme-support)])
                                            (list (string=? a b) (file-exists? a) (file-exists? b) (equal? a a2) (equal? b b2))))))
            '(#f #t #t #t #t)))
    (test-error "a Scheme island's name goes into URLs: letters, digits, - and _"   ; chezstro-88b.5
                (build (list counter '("src/islands/It's.ss" . "(define (render p) 1)")) (cons "si-badname" hydrated))
                "src/islands/It's.ss: a Scheme island's name is letters, digits, - and _")
    (test "a Scheme island's change remounts islands in dev"
          (islands-only-change? '(("i/Counter.ss" . 1)) '(("i/Counter.ss" . 2)) "i") #t))
  (test "prop reads an alist, with a default"
        (let ([env (copy-environment (scheme-environment) #t)])
          (for-each (lambda (f) (eval f env)) shared-forms)
          (list ((eval 'prop env) '((a . 1)) 'a) ((eval 'prop env) '((a . 1)) 'b) ((eval 'prop env) '((a . 1)) 'b 7)))
        '(1 #f 7))))

;; chezstro-599
;; Real Node, esbuild and React (the showcase's node_modules), so what the
;; fake Node scripts can't see is tested: esbuild leaving chezstro's modules
;; as imports but not an entry point under a folder named _chezstro, and
;; Node resolving them. Skipped without node or the showcase's packages.
(group "real node"
  (define modules (path-join (current-directory) "examples/showcase/node_modules"))
  (define ready?
    (and (zero? (system "command -v node >/dev/null 2>&1"))
         (for-all (lambda (p) (file-exists? (path-join modules p "package.json"))) '("esbuild" "react" "react-dom"))))
  (define (site name island)
    (let ([root (make-project (string-append "real-node/_chezstro/" name)
                  `(("chezstro.config.ss" . "((import-map . ((\"react\" . \"https://esm.sh/react@19\") (\"react/jsx-runtime\" . \"https://esm.sh/react@19/jsx-runtime\") (\"react-dom/\" . \"https://esm.sh/react-dom@19/\"))) (env . ((PUBLIC_X string client public (default . \"from env\")))))")
                    ("src/actions.ss" . "(define-action 'save #f (lambda (input) \"ok\"))")
                    ("src/islands/C.tsx" . ,island)
                    ("src/pages/index.ss" . "`(p (island (@ (component \"C\") (framework \"react\") (client \"load\"))))")))])
      (system (format "ln -s '~a' '~a'" modules (path-join root "node_modules")))
      root))
  (if (not ready?)
      (printf "  (skipped: needs node and just showcase-install)\n")
      (dynamic-wind
        (lambda () (putenv "CHEZSTRO_NODE" ""))
        (lambda ()
          (test "a .tsx island importing env.js and actions.js renders in Node, under a folder named _chezstro"
                (let ([root (site "ok" "import { PUBLIC_X } from '/_chezstro/env.js';\nimport { actions } from '/_chezstro/actions.js';\nexport default function C() { return <b>{PUBLIC_X}:{typeof actions.save}</b>; }\n")])
                  (build-site root)
                  (let ([html (read-file-string (path-join root "dist/index.html"))])
                    (list (contains? html "<b>from env<!-- -->:<!-- -->function</b>")
                          (contains? (read-file-string (path-join root "dist/_islands/C.js")) "/_chezstro/env.js"))))
                '(#t #t))
          (test-error "an action called while rendering fails the build, and Node lives on"
                (build-site (site "call" "import { actions } from '/_chezstro/actions.js';\nexport default function C() { actions.save(); return <b>x</b>; }\n"))
                "actions.save was called while rendering on the server")
          (test "the next render still works"
                (let ([root (site "after" "export default function C() { return <b>again</b>; }\n")])
                  (build-site root)
                  (contains? (read-file-string (path-join root "dist/index.html")) "<b>again</b>"))
                #t))
        (lambda () (putenv "CHEZSTRO_NODE" "")))))

;; ------------------------------------------------------------ report
(for-each (lambda (f) (printf "FAIL ~a\n" f)) (reverse failed))
(printf "\n~a passed, ~a failed\n" passed (length failed))
(exit (if (null? failed) 0 1))
