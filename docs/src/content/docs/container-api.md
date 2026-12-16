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
  collections and middleware once; then render as often as you like, from
  any thread. Processed images go to `.chezstro-cache/container/`, never
  into `dist/`; a server island's key is the build's
  (`.chezstro-cache/islands.key`).
- **`(render-component c name [props children request])`**: `name` is a
  component's symbol, `props` an alist, `children` a list of SXML nodes.
  The styles the component noted come first in a `<style>`, and the islands
  script when it has islands. `request` is a URL path or a request, for
  components that read it. If the middleware answers instead (a 403), it's
  an error.
- **`(render-page c request)`**: a page (`.ss`, Markdown, `.html`) or
  endpoint, routes tried in the server's order. A prerendered page renders
  as the build writes it (no request, through the middleware and
  `transform-html`), for the paths its `get-static-paths` gives; an
  on-demand one renders for the request, middleware rewrites included (to a
  prerendered page, rendered afresh). As on the server, a prerendered page
  wins over an on-demand route for the same path. The build's own URLs work
  too (`/404.html`), and a path without its `/` or `.html`. Paths don't include `base`. Redirects, actions'
  `/_actions/` endpoint and `public/` files are the server's, not pages:
  they aren't here. A streamed response's body is a stream; `render-page-html`
  refuses it.
- **`(render-page-html c request)`**: the body of a page that answers 200;
  any other status is an error.
- **`(container-request path [headers method body])`**: a request, `GET`
  without headers by default.
