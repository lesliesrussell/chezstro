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

```scheme {3-4} title="src/components/Card.ss"
;; A component is a procedure from props to SXML
(define-component (Card title [href "#"])
  `(a (@ (class "card") (href ,href))
      (h2 ,title)
      (slot)))
```

Code blocks are highlighted at build time, with no JavaScript. The fence
` ```scheme {3-4} title="..." ` marks lines 3–4 and adds the caption.

```js
// src/islands/Counter.js: the only JS this site ships
export default function hydrate(el, { start = 0 }) {
  let count = start;
  el.querySelector('output').textContent = `${count}`;
}
```

## What works

- File-based routing with dynamic `[params]`
- Layouts, components and *slots*
- Content collections with schemas
- Islands of interactivity, with zero JS everywhere else
