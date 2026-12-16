---
title: API reference
description: Everything pages, components and integrations can call.
section: Reference
order: 3
---
Pages, components, layouts, middleware, actions and integrations see these
bindings, plus all of `(chezscheme)`.

## Page context

| Name | |
|---|---|
| `params`, `props`, `url` | the page's route parameters and props (alists) and its path |
| `(param 'k [default])`, `(prop 'k [default])` | one parameter or prop |
| `(current-url)`, `(current-file)` | the page being built and its source file |
| `(static-path params [props])` | one element of `get-static-paths`' result |
| `(paginate items size [params] [props])` | static paths for a paginated route |
| `(config-ref 'key [default])` | a [configuration](../configuration/) value |
| `(dev-mode?)` | true under `chezstro dev` |
| `(env-get 'NAME [default])` | a declared [environment variable](../environment-variables/), typed |
| `(href "/path/")` | the path with `base` applied |
| `(site-url [path])` | the absolute URL on `site` (the current page without a path; just the `href` path when `site` isn't set) |

## Components

| Name | |
|---|---|
| `(define-component (Name field [field default] ...) body)` | a component used as `(Name (@ (field v)) children...)` |
| `(register-component! 'Name proc)` | register a procedure `(lambda (props children) ...)` as a component |
| `(prop-ref props 'k [default])` | read a prop inside such a procedure |
| `Image`, `Picture`, `Code`, `ViewTransitions` | built-in components; see [Images](../images/), [Syntax highlighting](../syntax-highlighting/), [View transitions](../view-transitions/) |
| `(slot)`, `(slot (@ (name "x")) fallback...)` | where children go |
| `(island (@ (component "X") (client "visible") (props alist)))` | an [island](../islands/) |
| `(class-list "a" (cons on? "b") #f)` | a class attribute, or `#f` when none apply |
| `(raw "<b>html</b>")` | HTML inserted as is |

## Content

| Name | |
|---|---|
| `define-collection`, `get-collection`, `get-entry`, `get-entries` | see [Content collections](../content-collections/) |
| `(Stylesheet (@ (src "global.css")))` | a [stylesheet](../stylesheets/) from `src/styles/`, processed and linked under a hashed name |
| `(Script (@ (src "main.ts")))` | a [script](../stylesheets/#scripts) from `src/scripts/`, bundled and loaded as a module |
| `(Font (@ (css-variable "--font-x") (preload #t)))` | a configured [font](../fonts/): `@font-face` rules, the variable, preloads |
| `(server-island (@ (component "Name") (props alist)) fallback ...)` | a [server island](../server-islands/) |
| `(glob pattern)`, `(file path)` | [loaders](../content-collections/#loaders) for `define-collection` |
| `(fetch-text url)`, `(fetch-json url)` | a GET through `curl` |
| `reference?`, `reference-collection`, `reference-id` | [references](../content-collections/#references) |
| `(entry-ref e 'k [default])`, `entry-slug`, `entry-id`, `entry-data`, `entry-body`, `entry-file`, `entry-collection`, `entry?` | an entry's parts |
| `render-entry`, `entry-headings`, `entry-draft?` | its body as SXML, its headings, its draft flag |
| `(md "text")`, `(md-inline "text")` | Markdown to SXML; `md-inline` leaves out the `<p>` |
| `(markdown-headings nodes)` | the headings of rendered Markdown |

## Requests and responses

For [on-demand pages](../on-demand-rendering/), [middleware](../middleware/)
and [actions](../actions/).

| Name | |
|---|---|
| `(request-method)`, `(request-path)`, `(request-url)`, `(request-body)` | the request |
| `(request-query "k")`, `(request-form "k")`, `(request-header "name")`, `(request-cookie "name")` | one value from it; `(request-query)` and `(request-form)` give the whole alist |
| `(on-demand?)` | true while rendering a request |
| `(set-status! 404)`, `(set-header! "Name" "v")`, `(set-cookie! "name" "v" [options-alist])` | change the response |
| `(response body [status] [headers])`, `(redirect url [status])` | a complete response to return |
| `(stream-response (lambda (send) ...) [status] [headers])` | a response sent in pieces ([streaming](../on-demand-rendering/#streaming)) |
| `response?`, `response-status`, `response-body`, `response-headers`, `(response-with-header res name v)` | inspect or copy one |
| `(sequence mw ...)`, `(local-ref 'k [default])`, `(local-set! 'k v)`, `(locals)` | middleware |
| `define-action`, `(action-error code message [fields])`, `action-result`, `action-url`, `action-endpoint` | [actions](../actions/) |
| `(session-get 'k [default])`, `session-set!`, `session-delete!`, `session-keys`, `session-id`, `session-regenerate!`, `session-destroy!` | [sessions](../sessions/) |
| `(url-encode s)` | percent-encode a query value or path segment |

## Images, code and locales

| Name | |
|---|---|
| `(stylesheet-url "global.css")`, `(script-url "main.ts")` | a processed [stylesheet](../stylesheets/) or [script](../stylesheets/#scripts)'s URL |
| `(image-url "hero.jpg" [width] [format])`, `(image-size "hero.jpg")` | a processed [image](../images/)'s URL, and `(width . height)` |
| `(highlight-code code lang)`, `(code-block code info)` | [highlighting](../syntax-highlighting/) as data or as a code block |
| `(current-locale)`, `(locale-url "fr" [path])`, `(i18n-locales)`, `(i18n-default-locale)`, `(strip-locale url)` | [locales](../i18n/) |

## Data and strings

| Name | |
|---|---|
| `(alist-ref a 'k [default])`, `(alist-ref* a 'x 'y)` | look up, or look up a nested path |
| `(sort-by key list [less?])`, `(take list n)` | sort alists or entries by a field (or by a procedure); the first n |
| `(format-date d 'long)` | `'long`, `'short`, `'iso` or `'rfc822` |
| `(slugify "Hello World")` | `"hello-world"` |
| `(json->string v)` | JSON text |
| `string-prefix?`, `string-suffix?`, `string-contains`, `(string-split s #\,)`, `(string-join list sep)`, `string-trim`, `string-replace-all` | strings; `string-split` splits on a character |

## For integrations

| Name | |
|---|---|
| `integration` | define one; see [Integrations](../integrations/) |
| `sxml->html`, `sxml-text`, `sxml-attrs`, `(sxml-attr node 'name [default])`, `sxml-children` | work with SXML in transform hooks |
| `read-file-string`, `write-file-string`, `path-join`, `directory-walk`, `(src-path part ...)` | files |
