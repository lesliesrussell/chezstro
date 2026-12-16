---
title: Integrations
description: Hooks into the config, the build and the dev server.
section: Guides
order: 13
---
An integration is a Scheme file that hooks into the config, the Markdown and HTML of every page, the build and the dev server.

```scheme
;; src/integrations/external-links.ss
(integration "external-links"
  'transform-markdown
  (lambda (nodes) (map mark-external-links nodes)))
```

```scheme
;; chezstro.config.ss
(integrations . ("src/integrations/external-links.ss" "sitemap"))
```

Each entry is either a file, evaluated in the page environment and ending in
an `integration` value, or the name of a built-in. Hooks run in list order:

| hook | called with | returns |
|---|---|---|
| `config` | the config alist | the new config alist |
| `build-start` | out-dir | — |
| `transform-markdown` | the SXML nodes of every Markdown render | nodes |
| `transform-html` | each `.html` page and its URL | html string |
| `build-done` | out-dir, `(url . file)` pages | — |
| `dev-request` | method and raw path (`chezstro dev` only) | `#f` or `(status content-type body)` |

A `config` hook may also change `integrations` or `sitemap`: the list is
loaded again, and integrations it adds get their own `config` hook. The
sitemap is the built-in `"sitemap"` integration. It's added automatically
unless you list it yourself or set `(sitemap . #f)`. An error inside a hook is
reported with the integration's name. Keep integration files under `src/` so
`chezstro dev` reloads them. `dev-request` gets no request body.
