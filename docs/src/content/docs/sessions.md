---
title: Sessions
description: Per-visitor state kept on the server.
section: Server
order: 4
---
Pages rendered on demand can keep data on the server between requests. The
browser holds only a random 256-bit id in an http-only `SameSite=Lax`
cookie. A session is loaded the first time a page uses it and saved, with
its cookie, only when it changed, so visitors who never get one set no
cookie.

```scheme
(session-set! 'cart (cons (param 'id) (session-get 'cart '())))
```

| | |
|---|---|
| `(session-get 'key [default])` | read a value |
| `(session-set! 'key value)` / `(session-delete! 'key)` | change it |
| `(session-keys)`, `(session-id)` | what's stored; the id, or `#f` before the first save |
| `(session-regenerate!)` | a new id for the same data: do it on login, so a planted id is useless |
| `(session-destroy!)` | delete the session and clear the cookie |

```scheme
(session . ((driver . memory)        ; default; forgotten on restart. fs: one file per session
            (dir . ".sessions")      ; fs only; relative to the project
            (ttl . 86400)            ; seconds; renewed once half has passed
            (cookie . "chezstro_session")
            (secure . #f)))          ; #t behind HTTPS
```

The `fs` driver writes values with `write`, so they must read back `equal?`
(no procedures or records). A standalone bundle's project directory is
replaced on every build, so give `fs` an absolute `dir` in production.
Sessions work in middleware too, which is the place for a login check;
middleware also runs for prerendered pages at build time, where there is no
session, so guard it with `(on-demand?)`. A session expires `ttl` seconds
after it was last saved, and is saved again when a request finds it more
than half expired. The `fs` store is a private (0700) directory when chezstro creates it (one
you make yourself should be 0700 too: the file names are the ids), and a
failed write or delete is a 500, so a logout never quietly fails. The
memory driver hands back stored values themselves: change a list or vector
you read only through `session-set!`.
