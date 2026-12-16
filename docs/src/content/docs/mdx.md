---
title: Components in Markdown
description: Components and Scheme expressions inside Markdown.
section: Guides
order: 4
---
`.mdx` files are Markdown that can also contain components and Scheme expressions.

```md
Published {,(format-date (alist-ref frontmatter 'date))}.

{(island (@ (component "Counter") (client "visible")))}

:::(Callout (@ (type "tip")))
Containers hold **Markdown**; close them with `:::`.
:::
```

`.mdx` files (pages in `src/pages/` or collection entries) can embed:
- **`{(...)}`:** literal SXML. Components and islands expand as usual.
- **`{,(...)}`:** a Scheme expression evaluated at build time in the project
  environment, with `frontmatter` bound. Strings become text and lists become
  SXML.
- **Containers:** an element opened with `:::(...)`. Everything up to the
  matching `:::` is parsed as Markdown and becomes its children; containers
  nest.

An expression that fills its whole line is a block; anywhere else it's inline.
`\{` gives a literal brace, and braces inside code are never touched. Plain
`.md` files treat braces as text.
