---
layout: Post
title: About
description: What chezstro is.
---
chezstro is an [Astro](https://astro.build)-style static site generator written
in [Chez Scheme](https://cisco.github.io/ChezScheme/).

## Pages

Files in `src/pages/` become routes. `.ss` pages evaluate to SXML; `.md`
pages render through the layout named in their frontmatter.

## Components

```scheme
(define-component (Card title [href "#"])
  `(a (@ (href ,href)) (h2 ,title) (slot)))
```
