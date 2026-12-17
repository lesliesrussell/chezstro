---
title: Environment variables
description: Typed settings and secrets, checked before anything is built.
section: Guides
order: 15
---
Declare the variables a site needs in `chezstro.config.ss`. chezstro checks
them when a build or a server starts, reports every problem at once, and
gives pages typed values.

```scheme title="chezstro.config.ss"
((env . ((API_URL string client public)
         (API_KEY string secret)
         (PORT integer (default . 8080))
         (MODE (one-of "dev" "prod") (default . "dev"))
         (DEBUG boolean optional))))
```

A variable is `(NAME type option ...)`.

| Type | Accepts |
|---|---|
| `string` | any text |
| `number`, `integer` | JSON numbers; `integer` without a fraction |
| `boolean` | `true`, `false`, `1`, `0`, `yes`, `no` |
| `(one-of v ...)` | one of the listed strings or numbers |

| Option | |
|---|---|
| `server` (default), `client` | `client` variables are also available to island scripts |
| `secret`, `public` | `string` variables on the server are secret unless marked `public`; every other type is public unless marked `secret`; `client` variables must be public |
| `optional` | may be unset; `env-get` returns `#f` |
| `(default . v)` | the value when unset |

## Values

Values come from the process environment first, then from a `.env` file in
the project:

```sh title=".env"
API_URL=https://api.example.com
API_KEY="sk-live-..."
```

An empty value counts as unset. Lines are `NAME=value` (`export NAME=value`
works too) and a later line wins. `#` starts a comment, also after a value.
`"Double quotes"` allow `\n`, `\t` and `\"` escapes and may span several
lines (for PEM keys, say); `'single quotes'` keep the text as it is. If a
variable is missing or has the wrong type, `build`, `preview` and `serve`
stop with a list of the problems, and `dev` shows the list as its error
page until you fix it. New projects
list `.env` in `.gitignore`; keep it out of version control. The
[standalone server](../deploying/) doesn't copy `.env` either: give the
server its variables in its environment.

## Reading them

```scheme
(env-get 'API_URL)        ; "https://api.example.com"
(env-get 'PORT)           ; 8080, a number
(env-get 'DEBUG "off")    ; the default when unset
```

Pages, components, middleware and actions can read every variable. Island
scripts import the client ones:

```js
import { API_URL } from "/_chezstro/env.js";
```

With a `base`, the path starts with it (`/docs/_chezstro/env.js`). An island
rendered on the server gets the same values there (see
[framework islands](../framework-islands/)).

## Secrets

A secret can be used while building, for example to fetch data, but it must
not end up in the site: if a secret text value of eight characters or more
appears in any built file other than images, fonts, media and archives, as
written, HTML-escaped, JSON-escaped or percent-encoded, the build fails and
names the variable and the file. Error messages show `<secret>` instead of a
secret's value. Pages rendered [on demand](../on-demand-rendering/) read
secrets per request; what they send is up to you.
