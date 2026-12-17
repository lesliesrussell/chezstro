---
title: On-demand rendering
description: Pages rendered per request, endpoints, cookies and the production server.
section: Server
order: 1
---
Pages are prerendered by default. To render a page or endpoint for every
request, put `(define prerender #f)` in it. To make that the default, set
`(output . server)`, then opt individual pages back into prerendering with
`(define prerender #t)`. The value can be any expression, e.g.
`(define prerender (not (config-ref 'preview-mode #f)))`. It's evaluated at
build time and must be `#t` or `#f`. On-demand routes can be dynamic (`[id].ss`) without
`get-static-paths`; `param` reads the URL.

```scheme
;; src/pages/api/[id].json.ss  — answers any method
(define prerender #f)
(response (json->string `((id . ,(param 'id)) (method . ,(request-method))))
          200 '(("Content-Type" . "application/json")))
```

```scheme
;; src/pages/subscribe.ss
(define prerender #f)
(if (string=? (request-method) "POST")
    (let ([email (request-form "email")])
      (set-cookie! "subscribed" "1" '((max-age . 31536000) (http-only . #t)))
      (redirect (string-append "/thanks/?email=" (url-encode email)) 303))
    `(Base (@ (title "Subscribe")) (form (@ (method "post")) (input (@ (name "email"))))))
```

| reading the request | shaping the response |
|---|---|
| `(request-method)`, `(request-path)`, `(request-url)` | `(set-status! 404)` |
| `(request-query)` / `(request-query "q")` | `(set-header! "Cache-Control" "max-age=60")` |
| `(request-header "accept")` | `(set-cookie! name value '((max-age . n) (path . "/") (http-only . #t) (secure . #t) (same-site . "Lax")))` |
| `(request-cookie "session")` | return `(redirect "/login")` or `(redirect url 301)` |
| `(request-form "name")` (urlencoded), `(request-body)` | return `(response body status headers)` for full control |
| `(on-demand?)` | `(url-encode s)` |
| | return `(stream-response (lambda (send) ...))` to [stream](#streaming) |

Each request gets its own `(random n)` sequence, seeded from the system, so
an on-demand page, endpoint, action or middleware sees different values on
every request. `chezstro build` starts from Chez's fixed seed, so a
prerendered page that uses `random` comes out the same each build (in
`chezstro dev`, a rebuild after an edit may differ). For anything secret, such
as tokens, use `/dev/urandom` rather than `random`.

## Streaming

A page or endpoint rendered on demand can send its body in pieces, as they
are ready, instead of all at once:

```scheme title="src/pages/report.txt.ss"
(define prerender #f)
(stream-response
  (lambda (send)
    (send "Report\n")
    (for-each (lambda (row) (send (format "~a\n" row)))
              (slow-rows)))           ; each line goes out as soon as it's made
  200 '(("Content-Type" . "text/plain")))
```

`send` takes a string, a bytevector or an SXML element, and each call goes
to the browser at once. That suits slow data, large exports and
server-sent events.

- **Context.** The producer runs after the page and the middleware have
  returned, but with the same request, locals, config and session (to read)
  around it. SXML is expanded like a page, with the project's components
  (from `src/components/` and layouts; not ones the page file defines
  itself); their scoped styles come inline, since the `<head>` may be gone
  already. A `send` called from another thread runs without this context:
  send strings from there.
- **What's sealed.** The headers went out before the producer runs, so set
  the status, headers and cookies before returning the response:
  `set-header!`, `set-cookie!` and changing the session are errors inside it.
- **Whole pages.** A streamed page is sent exactly as written: start with
  `"<!doctype html>"` and your own `<head>`. chezstro adds nothing to it (no
  island or live-reload scripts, no integration `transform-html` hooks).
- **`send` belongs to its stream.** Once the producer returns (or fails, or
  the client leaves), `send` raises "the stream has ended" instead of
  writing. Other threads may call it while the stream is open, one chunk at
  a time: a list of subscribers' `send`s works for server-sent events.
- **Limits.** At most 32 streams are open at once; more get a `503` with
  `Retry-After`, so long streams can't take every connection. The limit
  counts every open stream, short ones too. A producer
  that waits for events only notices a client that left when it next sends:
  send a comment line (`": ping\n\n"`) every 15 s or so.
- Middleware sees the response but not its contents (`response-body` is a
  stream). Streams aren't gzipped, and `X-Accel-Buffering: no` asks proxies
  such as nginx not to hold the pieces back.
- If the producer fails, the server logs the error and cuts the response
  short, so the browser can tell it's incomplete.
- Clients speaking HTTP/1.0 get the same bytes, with the connection closed
  at the end.
- A prerendered page can't stream: the build stops and asks for
  `(define prerender #f)`.

`chezstro build` writes the prerendered pages and lists the on-demand routes
(`λ`). `chezstro serve` (the same as `preview`) serves `dist/` and renders
on-demand routes from `src/`, so deploy the whole project, or set
`(adapter . standalone)` to make `dist/` self-contained (see
[Deploying](../deploying/)). Static files and
redirects win over on-demand routes. Request bodies are limited to 1 MiB
(change it with `(max-body . "10M")`, or a byte count) and must have a
Content-Length; chunked uploads get a 411. A body may take 2 s plus
1 s per 64 KiB to arrive, after which the server answers 408.
Header values can't contain CR or LF. The server handles up to 64
connections at once, each on its own thread, and serves static files and
renders on-demand pages in parallel. Connections stay open for more
requests (HTTP/1.1 keep-alive, including pipelined requests) until 5 s pass
idle, 100 requests have been served, or the server is near its connection
limit. Text responses of 1 KiB or more (HTML, CSS, JavaScript, JSON, SVG,
XML) are sent gzipped to clients that accept it, using the system zlib
when there is one; static files are compressed once and cached. A
response that sets its own `Content-Encoding` or
`Cache-Control: no-transform` is left as it is. Send that header from
a page that shows a secret (a token, say) next to text taken from the
request: compressing both together can leak the secret a byte at a time
(the BREACH attack). A gzipped response's ETag is weak (`W/"..."`), so a
page that answers `If-None-Match` itself should compare ETags without
the `W/`. Static files of more than 8 MiB are sent uncompressed. Each request's state (request, locals,
session, components a page defines) belongs to its thread, but your own
top-level variables in `src/` are shared, so guard any you change with a
mutex. Each page is compiled once and then called per request. A page
that `set!`s a variable from `src/`, or defines a name that already
exists (`url`, `params`, a component), runs the slower way instead: in a
fresh copy of the project's environment each time, as on the top level.
Output from `display` or `printf` in pages can interleave between
requests; chezstro's own log lines don't. `dev` renders one request at a time, since it rebuilds in whichever
request notices a change. For production, run it behind a reverse proxy. `chezstro check` treats links to
on-demand routes as valid.

Caching under `preview` and `serve`: the images chezstro writes to `_assets/`
have hashed names (`photo.3knroetu.800w.avif`) and are sent with
`Cache-Control: public, max-age=31536000, immutable`. `_assets/` belongs to
chezstro, so a build with a `public/_assets/` folder fails. Other
files get `public, max-age=0, must-revalidate` with an `ETag` and
`Last-Modified`, so a revalidation costs a `304`. On-demand responses are
`no-store` unless the page calls `(set-header! "Cache-Control" ...)`. `dev`
never caches.

The server allows 2 s for a request's headers to arrive. IPv6 zone ids
(`fe80::1%en0`) are not supported in `--host`.
