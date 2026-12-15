---
title: Islands architecture
date: 2026-12-01
description: Shipping JavaScript only where a page needs it.
tags: [islands, javascript]
---
Most of a page is static HTML. Interactive parts are **islands**:

```scheme
`(island (@ (component "Counter") (client "visible") (props ((start . 5)))))
```

The island runtime is only linked on pages that use one. Directives:

| client    | hydrates when                     |
|-----------|-----------------------------------|
| `load`    | immediately                       |
| `idle`    | the browser is idle               |
| `visible` | the island scrolls into view      |
| `media`   | a media query matches             |
| `only`    | immediately, without server render |
