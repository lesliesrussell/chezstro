---
title: Container API
description: Render components and pages outside a build, for tests and other servers.
section: Guides
order: 17
---
Render your components and pages outside a build: in tests, or from
another server. `(chezstro container)` opens a project and renders from it,
the way `chezstro build` and `serve` would.

```scheme
(import (chezscheme) (chezstro container))

(define c (open-container "path/to/site"))

;; a component, with props and children -> an HTML string
(render-component c 'Card '((title . "Hello")) '((p "Some text")))

;; a page -> its HTML, the same as the build writes
(render-page-html c "/blog/hello/")

;; a page or endpoint -> a response, with its status and headers
(define r (render-page c (container-request "/api/hi/?name=Ada" '(("Accept" . "application/json")))))
(response-status r)    ; 200
(response-headers r)   ; (("Content-Type" . "application/json") ...)
(response-body r)
```

Run it with `chez --libdirs <chezstro>/lib --script test.ss`.

- **`(open-container root)`**, or `(open-container root #t)` to render as
  `chezstro dev` would. It reads the config, components, layouts,
  collections and middleware once; then render as often as you like.
- **`(render-component c name [props children request])`**: `name` is a
  component's symbol, `props` an alist, `children` a list of SXML nodes.
  The styles the component noted come first in a `<style>`, and the islands
  script when it has islands. `request` is a URL path or a request, for
  components that read it.
- **`(render-page c request)`**: a page, Markdown page or endpoint, through
  the middleware. A prerendered dynamic page answers only for the paths its
  `get-static-paths` gives, with their props. Paths don't include `base`.
- **`(render-page-html c request)`**: the body of a page that answers 200;
  any other status is an error.
- **`(container-request path [headers method body])`**: a request, `GET`
  without headers by default.
