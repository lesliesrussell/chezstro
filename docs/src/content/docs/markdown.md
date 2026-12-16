---
title: Markdown
description: Markdown pages and what the parser supports.
section: Guides
order: 4
---
CommonMark-style:
- **Headings:** ATX (`#`) and setext (underlined with `===` / `---`). Headings
  get unique ids, and layouts receive them as `headings`.
- **Links:** inline links, and reference links (`[text][ref]`, `[ref][]`,
  `[ref]`, with `[ref]: /url "title"` definitions anywhere in the document).
- **Blocks:** lists (loose and tight), blockquotes, GFM tables, raw HTML
  blocks, and fenced code with syntax highlighting.
