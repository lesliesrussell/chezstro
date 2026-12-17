---
title: Content Security Policy
description: A CSP for every built page, with hashes of its inline scripts and styles.
section: Guides
order: 16
---
A Content Security Policy tells the browser which scripts and styles a page
may run, so injected ones don't. Turn it on in the config:

```scheme title="chezstro.config.ss"
((csp . #t))
```

Every built page then gets a policy at the top of its `<head>`, right after
its `<meta charset>`:

```html
<meta http-equiv="content-security-policy"
      content="script-src 'self' https://esm.sh 'sha256-…'; style-src 'self' 'sha256-…'">
```

- **`'self'`:** the site's own files: islands, scripts, stylesheets and
  chezstro's runtime.
- **Hashes:** each inline `<script>` and `<style>` of that page, the import
  map and hoisted component styles included, and the islands runtime's own
  style.
- **The import map's sites:** `https://esm.sh` and the like, so framework
  islands still load.
- **Not in `chezstro dev`**, as in Astro: live reload and the dev toolbar
  are inline.

## Options

```scheme title="chezstro.config.ss"
((csp . ((directives . ("default-src 'self'" "img-src 'self' https://images.example"))
         (script-resources . ("'self'" "https://cdn.example"))
         (style-resources . ("'self'" "https://fonts.example"))
         (script-hashes . ("sha256-…"))
         (style-hashes . ("sha256-…")))))
```

| Key | What it does |
|---|---|
| `directives` | more directives, one per string. `script-src` and `style-src` (and their `-elem` and `-attr` forms) aren't allowed here |
| `script-resources`, `style-resources` | the sources allowed besides hashes, in place of `'self'` |
| `script-hashes`, `style-hashes` | more hashes (`"sha256-…"`, `sha384-` or `sha512-`), for scripts and styles a page adds at run time |
| `algorithm` | `"sha256"`, the only one |

`'strict-dynamic'` isn't supported: it would switch `'self'` off, and
chezstro's runtime loads from files.

## Limits

- **The client router** (`ViewTransitions` with `(router #t)`) loads pages
  normally under a policy, as Astro's `<ClientRouter />` doesn't work with
  its CSP either: a `<meta>` policy can only be tightened, so another page's
  inline scripts and styles couldn't run. Cross-document view transitions
  still animate.
- **`style` attributes** you write (`(p (@ (style "color: red")) ...)`, or
  React's `style={...}` rendered on the server) are blocked: use classes or
  scoped CSS. Setting `element.style` from JavaScript still works.
  chezstro's own (`transition-name`, aligned Markdown table columns) use
  rules and `align` instead.
- **Event-handler attributes** such as `onclick` are blocked: add listeners
  in a script.
- **Scheme islands** run in WebAssembly, so a page that hydrates one gets
  `'wasm-unsafe-eval'` in `script-src`; other pages don't. See
  [Scheme islands](/docs/scheme-islands/).
- **Server islands:** their HTML is fetched after the page, so their inline
  `<script>` and `<style>` elements need hashes in `script-hashes` and
  `style-hashes`.
- **HTML changed after the build hashes it** isn't covered: inline code an
  integration's `transform-html` or a middleware adds to the body, pages
  that return a `(response "<html>…")` or stream, and `.html` files in
  `public/` (served as written, with no policy).
- **A `<meta>` policy can't set** `frame-ancestors`, `report-uri` or
  `sandbox`; send those as headers from your host or middleware.
