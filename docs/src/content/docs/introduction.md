---
title: Introduction
description: An Astro-style static site generator written in Chez Scheme.
section: Start here
order: 0
---
chezstro builds websites the way [Astro](https://astro.build) does, with
[Chez Scheme](https://cisco.github.io/ChezScheme/) as the template language.
Pages are S-expressions, components are procedures, and a page ships **no
JavaScript** unless it uses an interactive island.

```scheme title="src/pages/index.ss"
(define posts (sort-by 'date (get-collection "blog") string>?))

`(Base (@ (title "Home"))
   (h1 "Hello from Scheme")
   (island (@ (component "Counter") (client "visible") (props ((start . 3)))))
   (ul ,@(map (lambda (p) `(PostCard (@ (post ,p)))) posts)))
```

## What you get

- **File-based routing:** `src/pages/about.ss` becomes `/about/`, with
  dynamic routes, rest parameters and pagination.
- **Components and layouts** that are plain Scheme procedures, with slots and
  scoped CSS.
- **Content collections:** Markdown and MDX with checked frontmatter.
- **Islands:** your own JavaScript or React, Preact, Vue, Svelte and Solid
  components, hydrated on load, idle, visible or a media query, or rendered only in the
  browser.
- **Images, syntax highlighting, view transitions, i18n and a sitemap**,
  all built in, and RSS from a small endpoint.
- **A server when you need one:** on-demand pages, middleware, actions and
  sessions, served by a production server with keep-alive and gzip.

All it needs is Chez Scheme 10. ImageMagick, `cwebp` or `sips` resize
images when present, the system zlib compresses server responses, and git
fetches remote templates. This site is built with chezstro.

## Next

Start with the [quick start](../quick-start/). If you know Astro, the
[Astro mapping](../coming-from-astro/) shows where each feature lives.
