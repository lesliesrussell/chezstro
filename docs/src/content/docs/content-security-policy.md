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

Every built page then starts its `<head>` with a policy like this one:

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
         (style-hashes . ("sha256-…"))
         (strict-dynamic . #t))))
```

| Key | What it does |
|---|---|
| `directives` | more directives, as written. `script-src` and `style-src` aren't allowed here |
| `script-resources`, `style-resources` | the sources allowed besides hashes, in place of `'self'` |
| `script-hashes`, `style-hashes` | more hashes, for scripts and styles a page adds at run time |
| `strict-dynamic` | adds `'strict-dynamic'`: scripts the allowed ones load are allowed too |
| `algorithm` | `"sha256"`, the only one |

## Limits

- **`style` attributes** (`(p (@ (style "color: red")) ...)`, or React's
  `style={...}` rendered on the server) are blocked: use classes or scoped
  CSS. Setting `element.style` from JavaScript still works.
- **Event-handler attributes** such as `onclick` are blocked: add listeners
  in a script.
- **A `<meta>` policy can't set** `frame-ancestors`, `report-uri` or
  `sandbox`; send those as headers from your host or middleware.
- **Server islands:** their HTML is fetched and inserted, so its inline
  `<script>` elements don't run in any case; their `<style>` needs a hash in
  `style-hashes`.
