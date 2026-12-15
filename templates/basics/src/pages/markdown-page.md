---
layout: Prose
title: A Markdown page
description: Markdown pages live in src/pages too.
---
# A Markdown page

This page is `src/pages/markdown-page.md`. Its frontmatter says
`layout: Prose`, so the Markdown is rendered inside
`src/layouts/Layout.ss`, which receives `title`, `description`, `headings`
and `url` as props.

## What Markdown can do

- **Bold**, *italic*, ~~strikethrough~~, `inline code` and [links](/)
- Tables, blockquotes, setext and ATX headings, reference links
- Fenced code, highlighted at build time with no JavaScript:

```scheme title="src/pages/hello.ss"
(define greeting "Hello")

`(Layout (@ (title "Hello"))
   (h1 ,greeting ", world"))
```

| You write | You get |
|---|---|
| `src/pages/about.md` | `/about/` |
| `src/pages/blog/first.md` | `/blog/first/` |

Want components inside Markdown? Rename the file to `.mdx` and write
`{(Card (@ (title "x")))}` between paragraphs.

[← Back home](/)
