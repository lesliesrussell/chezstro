---
title: Middleware
description: Code that runs around every request.
section: Server
order: 2
---
`src/middleware.ss` defines `on-request`, a procedure of one argument,
`next`. It runs around every page and endpoint: per request for pages
rendered on demand, and once per page at build time for prerendered ones.
`(next)` renders the page and returns its response; `on-request` returns
that response, a changed copy, or its own `(response ...)` or
`(redirect ...)`.

```scheme
;; src/middleware.ss
(define (auth next)
  (local-set! 'user (and (on-demand?) (request-cookie "user")))
  (if (and (on-demand?) (string-prefix? "/admin" (request-path)) (not (local-ref 'user)))
      (redirect "/login/")              ; short-circuit: the page never renders
      (next)))

(define (headers next)
  (response-with-header (next) "X-Frame-Options" "DENY"))

(define on-request (sequence headers auth))   ; outermost first
```

| In middleware | |
|---|---|
| `(next)` | render the page, returning its response, with the headers and cookies the page set |
| `(next (href "/other/"))` | render another route instead (a rewrite), keeping the browser's URL. The target includes `base`, like `redirect`, and keeps the query string unless it has its own. It renders fresh: nothing the first render set carries over. A built file, or the 404 page if nothing matches |
| `(local-set! 'key v)` | pass a value to the page, its layout and components, which read it with `(local-ref 'key [default])`; `(locals)` lists them |
| `(sequence mw ...)` | chain middleware; a rewrite in one still runs the rest |
| `(response-status r)` `(response-body r)` `(response-headers r)` | read a response |
| `(response-with-header r name value)` | a copy with a header set (`Set-Cookie` adds one) |

Everything a page can use works in middleware too: `request-*`,
`set-cookie!`, `set-header!`, `(current-url)`, `(on-demand?)`. At build time
there is no request, so check `(on-demand?)` before reading one or setting
headers. A prerendered page must come out with status 200 and can't be
rewritten, and the headers on its response are dropped (a static file has
none); `(define prerender #f)` makes it answer per request. `set-status!` and
`set-header!` in middleware before `(next)` set defaults the page can
change (a `Cache-Control` the page sets wins); after `(next)` they win. Static files served
by `dev`, `preview` and `serve` don't pass through middleware.
