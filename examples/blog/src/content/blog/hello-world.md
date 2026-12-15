---
title: Hello, world
date: 2026-11-02
description: The first post, rendered from Markdown by a static site generator written in Scheme.
tags: [meta, scheme]
---
Welcome to **chezstro**. This post lives in `src/content/blog/` and is rendered
by `src/pages/blog/[slug].ss`.

## Why Scheme?

Templates are just data. An HTML page is an S-expression:

```scheme
`(article (h1 ,title) (p "Hello"))
```

## What works

- File-based routing with dynamic `[params]`
- Layouts, components and *slots*
- Content collections with schemas
- Islands of interactivity, with zero JS everywhere else
