---
title: Actions
description: Server functions called from forms and scripts, with checked input.
section: Server
order: 3
---
Actions are server functions with checked input, callable from a form or
from a script. Define them in `src/actions.ss`:

```scheme
(define-action 'subscribe
  '((email string (min . 3))                 ; (name type option ...)
    (count integer optional (default . 1))
    (plan (one-of "free" "pro"))
    (agree boolean))
  (lambda (input)                            ; an alist, already checked
    (unless (session-get 'user) (action-error 'unauthorized "log in first"))
    `((subscribed . ,(alist-ref input 'email)))))
```

Types are `string`, `number`, `integer`, `boolean`, `any` and
`(one-of v ...)`; options are `optional`, `(default . v)`, and `(min . n)` /
`(max . n)` (a length for strings). Form values are text, so they are
converted: `"3"` for an `integer` (numbers use JSON's decimal syntax, at
most 400 characters, nothing infinite or NaN), a checkbox for a `boolean`
(unticked means `#f`), and an empty field counts as missing. A schema of `#f` passes the
input through as it came.

From a form, post to the page itself; the action runs first, then the page
renders and reads the result:

```scheme
(let ([r (action-result 'subscribe)])        ; #f unless this request ran it
  `(form (@ (method "post") (action ,(action-url 'subscribe)))   ; "?_action=subscribe"
     (input (@ (name "email")))
     ,(if (and r (alist-ref r 'error)) `(p "Check your email address") "")
     (button "Subscribe")))
```

From a script, `POST <base>_actions/subscribe` with a JSON object or a form
body, or use the generated helper:

```js
import { actions } from "/_chezstro/actions.js";
const { data, error } = await actions.subscribe({ email: "ada@example.com", agree: true });
// error: { code: "bad-request", message: "invalid input", fields: { email: "required" } }
```

With a `base`, the path starts with it (`/docs/_chezstro/actions.js`). An
island may import it too; while the island renders on the server, an action
called then fails, so call actions from event handlers or effects (see
[framework islands](../framework-islands/)).

A result is `((data . value))` or `((error . ((code . "...") (message .
"...") (fields . ((email . "required"))))))`; over HTTP it's the same as
JSON, with the error's status. `(action-error code message)` stops an
action with one of `bad-request` 400, `unauthorized` 401, `forbidden` 403,
`not-found` 404, `method-not-allowed` 405, `conflict` 409,
`payload-too-large` 413, `unprocessable-content` 422, `too-many-requests`
429 or `internal-server-error` 500. Any other error is a 500 whose message
shows only in `dev`. An action returns data to write as JSON, not a
`response` or `redirect`. Actions run inside the middleware and can use
sessions, cookies and locals. A POST whose `Origin` isn't the site's own
host, or whose `Sec-Fetch-Site` is `cross-site`, is refused with a 403
(CSRF protection). The site's own hosts are the `Host` header,
`X-Forwarded-Host` (for a proxy that rewrites `Host`), and the host of
`(site . "https://...")` in the config. A page that also handles its own POSTs should leave
those with `?_action=` alone.
