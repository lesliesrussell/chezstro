---
title: Server islands
description: Render part of a static page later, per visitor, with encrypted props.
section: Server
order: 5
---

A server island is a component that a page leaves out when it is built and
fetches from the server when it loads. The rest of the page stays static
and cacheable, while the island can show something different to every
visitor: their avatar, their cart, anything that reads cookies or the
session. It is chezstro's `server:defer`.

```scheme title="src/pages/index.ss"
`(main
   (h1 "Welcome")
   (server-island (@ (component "Avatar") (props ((size . 48))))
     (div (@ (class "avatar-placeholder")) "…")))   ; shown until it loads
```

```scheme title="src/components/Avatar.ss"
(define-component (Avatar size)
  (let ([avatar (session-get 'avatar)])
    `(img (@ (src ,(or avatar "/guest.png"))
             (width ,size) (height ,size) (alt "")))))
```

The built page holds the fallback and a small script. In the browser the
script fetches `<base>_server-islands/Avatar?p=<token>` and puts the
component's HTML in place of the fallback. If the request fails, the
fallback stays.

## What runs where

- The island's component must be in `src/components/`. Components defined
  inside a page aren't available when the island is fetched, so the build
  stops if you use one.
- It renders on each request, inside your [middleware](../middleware/),
  with cookies, the [session](../sessions/) and `current-request`.
- Its scoped styles come with it, client [islands](../islands/) inside it
  are hydrated, and it may contain server islands of its own.
- The response is sent with `Cache-Control: private, no-store`. A component
  that sets its own `Cache-Control` header replaces this.
- Islands need a server: `chezstro dev`, `preview` or `serve`, or a
  standalone build (`(adapter . standalone)`). On a static host, visitors
  see only the fallback.

## Props are encrypted

Props go to the browser inside the island's URL, so chezstro encrypts them.
Visitors can't read them, and can't change them or move them to another
component: the server answers `400` to any token it didn't make itself for
that component.

- Props must be plain data: strings, numbers, booleans, symbols and lists.
- **Encryption isn't permission.** A token never expires: anyone who has
  the page can fetch its island, with their own cookies, until the key
  changes. Decide who sees what from the session or the request inside the
  component, never from a prop such as a user id.
- In built pages the same props always give the same token, so rebuilding
  doesn't change pages that didn't change; anyone comparing two built pages
  can tell their islands' props are equal. Pages rendered on demand get a
  fresh token every time, so props a visitor can influence never confirm a
  guess. Tokens do show roughly how long the props are.
- Encryption uses [libsodium](https://libsodium.org/) (XChaCha20-Poly1305).
  Install it with `brew install libsodium` or `apt install libsodium23`. Set
  `CHEZSTRO_LIBSODIUM` to the library's path if chezstro can't find it.
  Sites without server islands don't need it.

### The key

The first build that uses a server island makes a random key in
`.chezstro-cache/islands.key`, readable only by you. Keep it out of version
control (the default `.gitignore` does). Since it lives with the cache,
`just clean-all` or a fresh CI checkout makes a new one, which is fine as
long as the pages are rebuilt with it. A standalone build copies it into
`dist/_server/`, which chezstro never serves; don't upload `dist/_server/`
to a static host.

Set `CHEZSTRO_ISLANDS_KEY`, in the environment or in `.env`, to use your
own key instead, for example when several servers share the work or when
you build on one machine and serve from another. The standalone bundle then
doesn't carry a key: give the server the same variable.

```sh
export CHEZSTRO_ISLANDS_KEY="$(openssl rand -base64 32)"
```

The key must be the same when building and when serving. Pages built with
an old key need rebuilding after the key changes; until then their islands
answer `400` and show the fallback.
