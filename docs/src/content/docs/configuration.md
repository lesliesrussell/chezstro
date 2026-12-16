---
title: Configuration
description: Every key chezstro.config.ss understands.
section: Reference
order: 1
---
`chezstro.config.ss` holds one alist. Every key is optional.

```scheme title="chezstro.config.ss"
((title . "My site")
 (site . "https://example.com")
 (base . "/")
 (format . directory))
```

## Site and output

| Key | Default | |
|---|---|---|
| `title` | none | the site's name, for templates to use (`chezstro new` writes one from the directory name) |
| `site` | none | the public URL. With it set, chezstro writes `sitemap.xml` and `site-url` makes absolute URLs |
| `base` | `"/"` | the path the site is served under; use `href` in pages so links follow it |
| `out-dir` | `"dist"` | where the build goes. It is deleted and rebuilt on every build, so chezstro only deletes a directory carrying its marker file, and refuses absolute paths, `..`, dot-directories, `node_modules`, `.git`, and anything inside `src/` or `public/` |
| `format` | `directory` | `directory` writes `about/index.html`, `file` writes `about.html` |
| `drafts` | dev only | `#t` always includes [drafts](../drafts/), `#f` never does |
| `redirects` | none | `(("/old" . "/new") ...)`; see [Deploying](../deploying/) |
| `deploy` | none | `netlify`, `cloudflare`, `vercel` or a list: writes the host's redirect and header files |
| `i18n` | none | locales, the default locale and fallbacks; see [Internationalization](../i18n/) |
| `dev-toolbar` | `#t` | the [dev toolbar](../cli/#the-dev-toolbar) in `chezstro dev` |
| `fonts` | none | self-hosted [fonts](../fonts/) for the `Font` element |
| `markdoc` | none | `((tags . ((callout . Callout))) (variables . ((v . "1"))))` for [Markdoc](../markdoc/) files |
| `env` | none | typed [environment variables](../environment-variables/), checked at build and server start |

## Rendering

| Key | Default | |
|---|---|---|
| `highlight` | `#t` | `#f` turns [syntax highlighting](../syntax-highlighting/) off |
| `code-theme` | `"ember"` | the highlighting theme: `ember`, `paper`, `auto` (follows the reader's light or dark setting) or `none` |
| `import-map` | none | module URLs for [framework islands](../framework-islands/) |
| `node-timeout` | `60` | seconds one Node render or asset build may take before it's stopped; `#f` for no limit |
| `jsx-import-source` | React's, or Preact's with only Preact in `import-map` | the JSX runtime for [TypeScript and JSX](../framework-islands/#typescript-and-jsx) islands and scripts |
| `minify` | `#t` | in builds (never in `dev`): stylesheets and scoped styles lose whitespace and comments; compiled islands and bundled scripts are minified by esbuild, and so is plain JavaScript when the project has esbuild installed. `#f` keeps everything as written |
| `integrations` | none | paths to [integration](../integrations/) files, or the built-ins `"sitemap"` (already on when `site` is set), `"robots"` and `"analytics"` |
| `sitemap` | `#t` | `#f` skips `sitemap.xml` even with `site` set |
| `robots` | none | the `"robots"` integration's policies ([integrations](../integrations/#robots)) |
| `analytics` | none | the `"analytics"` integration's provider ([integrations](../integrations/#analytics)) |
| `prefetch` | `#f` | `#t`, or `((prefetch-all . #t) (default-strategy . "viewport"))`: [prefetch](../prefetch/) pages before links are clicked |
| `csp` | `#f` | `#t`, or options: a [Content Security Policy](../content-security-policy/) meta on built pages, with hashes of their inline scripts and styles |

## Server

| Key | Default | |
|---|---|---|
| `output` | `static` | `server` renders pages per request unless they set `(define prerender #t)`; see [On-demand rendering](../on-demand-rendering/) |
| `adapter` | none | `standalone` writes `dist/_server/`, a self-contained server |
| `max-body` | `"1M"` | the largest request body, as `"10M"`, `"512K"` or a byte count |
| `session` | memory driver | the [session](../sessions/) store and cookie settings |

Pages can read any key, your own included, with `(config-ref 'key default)`.
