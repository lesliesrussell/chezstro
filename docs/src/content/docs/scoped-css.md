---
title: Scoped CSS
description: Styles that stay inside their component.
section: Guides
order: 2
---
A `(style ...)` inside a component applies to that component only.

```scheme
(define-component (Card title)
  `(article (h2 ,title) (slot)
     (style "h2 { color: tomato }  :global(.dark) h2 { color: salmon }")))
```

A `(style ...)` element in a component's template is removed from the
template. Its CSS is scoped to that component and added, once per page, to a
single `<style>` in `<head>`. Each element in the template, including slot
content written there, gets a `data-cs-<id>` attribute. Each selector gets
`:where([data-cs-<id>])`, so specificity doesn't change, and bare rules such as
`a { }` can't leak into other components. `@media`, `@supports`,
`@container` and `@layer` blocks are scoped; `@keyframes` and `@font-face` are
not. Pages only carry CSS for the components they render. Styles written
directly in a page aren't touched.

Nested CSS rules (`a { &:hover {} }`) are not scoped inside the block. Scoped
styles are combined into one sheet, so put `@import` in `public/` CSS instead.
