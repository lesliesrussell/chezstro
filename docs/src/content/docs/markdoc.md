---
title: Markdoc
description: Markdoc's tag syntax in .mdoc pages and collection entries.
section: Guides
order: 5
---

`.mdoc` files are Markdown with [Markdoc](https://markdoc.dev) tags. They
work wherever `.md` does: as pages in `src/pages/` and as collection
entries. Tags turn into your components, so content authors never write
Scheme.

```markdown
---
title: Install
---
# {% $frontmatter.title %} {% #install .big %}

{% callout type="tip" %}
You need **Chez Scheme {% $chezVersion %}** or later.
{% /callout %}

{% if $frontmatter.beta %}
This page is about a beta release.
{% else /%}
Stable.
{% /if %}

Press {% kbd %}Ctrl{% /kbd %} and {% kbd %}C{% /kbd %}.
```

## Tags and variables

Map tag names to components in the config:

```scheme
(markdoc . ((tags . ((callout . Callout) (kbd . Kbd)))
            (variables . ((chezVersion . "10")))))
```

A tag written with a capital letter (`{% Card title="x" /%}`) is the
component of that name and needs no mapping; if no such component exists
it's written out as that element, so check the spelling. An unmapped
lowercase tag is an error, so a typo there can't become a stray
`<calout>` element.

| Syntax | |
|---|---|
| `{% name key="v" %}` ... `{% /name %}` | a component around Markdown (on lines of their own) or inline text |
| `{% name key="v" /%}` | a component without children |
| `{% $frontmatter.title %}`, `{% $version %}` | a variable: the page's frontmatter, or `(variables ...)` from the config; dots reach into nested values |
| `{% if $x %}` ... `{% else $y /%}` ... `{% else /%}` ... `{% /if %}` | a conditional, as a block or inline; only `false`, `null` and undefined variables are false |
| `{% #id .class %}` at the end of a heading or paragraph | an annotation: sets its `id` and `class` |
| `.class`, `#id` inside a tag | `class` and `id` attributes for the component |

Attribute values are strings in double quotes, numbers, `true`, `false`,
`null`, variables, arrays (`[1, 2]`) and the functions `equals(a, b)`,
`not(x)`, `and(...)`, `or(...)` and `default(x, fallback)` (the fallback
when `x` is undefined). Components get strings, with numbers and booleans
as `"2"` or `"true"`; an array arrives as a list.

Tags inside code (fenced or inline) stay text, as if every fence had
Markdoc's `process=false`. Markdoc's partials, `table` tag, object values
(`{a: 1}`), `debug()`, custom functions, a function as content, node
overrides and validation schemas aren't supported. For Scheme expressions inside Markdown, use
[MDX](../mdx/) instead.
