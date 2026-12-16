---
title: How it works
description: The modules behind chezstro.
section: Reference
order: 4
---
chezstro is a set of Chez Scheme libraries under `lib/chezstro/`, run by `bin/chezstro`.

| Module | Role |
|---|---|
| `lib/chezstro/html.sls` | SXML to HTML/XML serializer |
| `lib/chezstro/markdown.sls` | Markdown (CommonMark subset + GFM tables/strikethrough) to SXML |
| `lib/chezstro/frontmatter.sls` | YAML-subset frontmatter |
| `lib/chezstro/components.sls` | component registry, slots, island expansion, style hoisting |
| `lib/chezstro/css.sls` | CSS selector scoping |
| `lib/chezstro/redirects.sls` | redirect config, pattern matching, redirect pages |
| `lib/chezstro/deploy.sls` | `_redirects`, `_headers` and `vercel.json` for static hosts |
| `lib/chezstro/scaffold.sls` | `chezstro new` templates and `chezstro add` config edits |
| `lib/chezstro/highlight.sls` | build-time syntax highlighting and themes |
| `lib/chezstro/images.sls` | image headers, variants, Image/Picture |
| `lib/chezstro/content.sls` | collections and schemas |
| `lib/chezstro/router.sls` | file-based routing |
| `lib/chezstro/build.sls` | the build pipeline; each page is compiled once into a procedure; middleware |
| `lib/chezstro/actions.sls` | actions: input checking, the `_actions/` endpoint, form results |
| `lib/chezstro/session.sls` | server-side sessions: memory and file stores |
| `lib/chezstro/server.sls` | HTTP dev/preview server over libc sockets (FFI); polling rebuild and live reload |
| `lib/chezstro/gzip.sls` | gzip through the system zlib (FFI) |
| `lib/chezstro/main.ss` | CLI |
