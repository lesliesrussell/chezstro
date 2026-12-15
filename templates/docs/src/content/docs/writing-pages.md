---
title: Writing pages
description: Frontmatter, sections, ordering and Markdown features.
section: Start here
order: 2
---
## Frontmatter

| Field | Type | Default | Meaning |
|---|---|---|---|
| `title` | string | (required) | Page heading and sidebar label |
| `description` | string | `""` | Lead paragraph and meta description |
| `section` | string | `Guides` | Sidebar group |
| `order` | number | `100` | Position within the group |
| `draft` | boolean | `false` | Hidden from builds, shown in `chezstro dev` |

## Markdown

Headings at level 2 appear in the "On this page" list. Code is highlighted at
build time:

```scheme title="src/content/config.ss"
(define-collection docs
  (title string)
  (section string "Guides")
  (order number 100))
```

> Blockquotes, tables, reference links and ~~strikethrough~~ all work.

## Adding a section

Add its name to `sections` in `chezstro.config.ss` to place it in the sidebar
order, then use it in a page's frontmatter.
