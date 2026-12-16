---
title: Markdown
description: Markdown pages and what the parser supports.
section: Guides
order: 3
---
A `.md` or `.mdx` file in `src/pages/` is a page. Its frontmatter
`layout:` names a component to wrap it in (`Base`, `Base.ss` or
`../layouts/Base.ss` all name `Base`):

```md title="src/pages/about.md"
---
title: About
layout: Base
---
# About us
```

The layout receives every frontmatter field as a prop, plus `frontmatter`
(the whole alist), `headings` and `url`, and the rendered Markdown as its
children. Without a layout the page is a bare HTML document.

## Syntax

CommonMark-style:
- **Headings:** ATX (`#`) and setext (underlined with `===` / `---`). Headings
  get unique ids, and layouts receive them as `headings`.
- **Links:** inline links, and reference links (`[text][ref]`, `[ref][]`,
  `[ref]`, with `[ref]: /url "title"` definitions anywhere in the document).
- **Blocks:** lists (loose and tight), blockquotes, GFM tables, raw HTML
  blocks, and fenced code with syntax highlighting.
