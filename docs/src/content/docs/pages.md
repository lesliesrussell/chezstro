---
title: Pages
description: File-based routes written as S-expressions.
section: Guides
order: 1
---
Every file in `src/pages/` is a route. A page is a list of Scheme forms
evaluated top to bottom; the **last value** is the page.

| File | URL |
|---|---|
| `src/pages/index.ss` | `/` |
| `src/pages/about.ss` | `/about/` (or `/about.html` with `(format . file)`) |
| `src/pages/blog/[slug].ss` | `/blog/hello/`, one page per static path |
| `src/pages/docs/[...path].ss` | any depth; `""` maps to `/docs/` |
| `src/pages/rss.xml.ss` | `/rss.xml`, an endpoint |
| `src/pages/post.md`, `post.mdx`, `post.mdoc` | `/post/`, a [Markdown page](../markdown/) ([MDX](../mdx/), [Markdoc](../markdoc/)) |
| `src/pages/old.html` | `/old/`, served as written (plus hoisted styles, islands and live reload) |
| `src/pages/404.ss`, `500.ss` | `404.html` and `500.html`, the error pages |

Files and directories whose names start with `_` are not routes, so helpers
can live next to pages.

## SXML

Pages and components return SXML: `(tag (@ (attr value) ...) child ...)`.
Strings are escaped; use `(raw "<b>html</b>")` to insert HTML verbatim. An
`html` root element gets a doctype. Attribute values may be strings, numbers,
`#t` (a bare attribute), `#f` (left out) or lists (joined with spaces). Any
element whose tag names a registered component is replaced by the component's
output, so components compose like markup.

```scheme title="src/pages/about.ss"
(define team '("Ada" "Grace"))

`(Base (@ (title "About"))
   (h1 "About us")
   (ul ,@(map (lambda (name) `(li ,name)) team)))
```

## Components and layouts

Files in `src/components/` and `src/layouts/` are loaded before pages.

```scheme title="src/components/Card.ss"
(define-component (Card title [href "#"])
  `(article (@ (class "card"))
     (h2 (a (@ (href ,href)) ,title))
     (slot)))
```

Use it as `(Card (@ (title "Hello") (href "/hello/")) (p "Body"))`. Children
fill `(slot)`; a named slot `(slot (@ (name "footer")) fallback...)` is filled
by a child with `(@ (slot "footer"))`.

## Dynamic routes

A page with brackets in its name defines `get-static-paths`, which returns one
`static-path` per page to build: its parameters, and props to pass along.

```scheme title="src/pages/blog/[slug].ss"
(define (get-static-paths)
  (map (lambda (e) (static-path `((slug . ,(entry-slug e))) `((entry . ,e))))
       (get-collection "blog")))

(define entry (prop 'entry))
`(Post (@ (title ,(entry-ref entry 'title))) ,@(render-entry entry))
```

Inside a page, `params` and `props` are alists (`(param 'slug)`,
`(prop 'entry)`), and `url` is the page's path.

## Pagination

In a `[page]` or `[...page]` route, `(paginate items page-size)` builds the
static paths. `(prop 'page)` then holds `data` (this page's items), `start`, `end`,
`size`, `total`, `current-page`, `last-page` and `url` (with `current`,
`prev`, `next`, `first` and `last`).

## Endpoints

A page whose name has a second extension, such as `rss.xml.ss` or
`data.json.ss`, is an endpoint: return a string, a bytevector, or SXML,
which is written as XML (as HTML for `*.html.ss`).

Any page or endpoint may also return a `response`. Prerendered, its body
becomes the file, so it must have status 200 (404 in `404.ss`, 500 in
`500.ss`) and no headers besides `Content-Type`, which is ignored: the
file's type comes from its name. Anything else, such as a redirect or a
cookie, needs the page rendered [on demand](../on-demand-rendering/).
Headers that [middleware](../middleware/) adds to a prerendered page are
dropped, since a file has none.
