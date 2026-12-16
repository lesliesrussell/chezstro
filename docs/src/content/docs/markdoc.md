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
| `{% partial file="_header.mdoc" variables={title: "Hi"} /%}` | another file's Markdoc, on a line of its own; see [Partials](#partials) |
| `{% table %}` ... `{% /table %}` | a table; see [Tables](#tables) |

Attribute values are strings in double quotes, numbers, `true`, `false`,
`null`, variables, arrays (`[1, 2]`), objects (`{name: "x", "other-key": 2}`) and the functions `equals(a, b)`,
`not(x)`, `and(...)`, `or(...)` and `default(x, fallback)` (the fallback
when `x` is undefined). Components get strings, with numbers and booleans
as `"2"` or `"true"`; an array arrives as a list, and an object as an alist.

Tags inside code (fenced or inline) stay text, as if every fence had
Markdoc's `process=false`. Markdoc's `debug()`, custom functions, a
function as content, node overrides and validation schemas aren't
supported. For Scheme expressions inside Markdown, use [MDX](../mdx/)
instead.

## Partials

```markdoc title="src/content/docs/intro.mdoc"
{% partial file="_shared/note.mdoc" variables={product: "chezstro"} /%}
```

```markdoc title="src/content/docs/_shared/note.mdoc"
**{% $product %}** is in beta. You're reading {% $frontmatter.title %}.
```

- **Paths:** `file` is relative to the file that uses it, as in Astro, and
  `/src/partials/x.mdoc` starts from the project's root. Start partials'
  names (or a folder's) with `_` so they aren't pages or entries. A
  partial's frontmatter is ignored.
- **A document of its own:** a partial's `[link]: /url` definitions are its
  own, and an error in it names the partial.
- **Variables:** a partial sees the page's variables, frontmatter included,
  and its own `variables`, which win. Markdoc does the same; Astro ignores
  `variables`.
- **Nesting:** partials can use partials, but a partial that includes
  itself, directly or not, is an error.
- **Mapping it away:** mapping `partial` in `(markdoc (tags ...))` makes it
  your component instead.

## Tables

```markdoc
{% table .compact %}
* Tool
* Language
---
* chezstro
* Chez Scheme
---
* Astro
* **TypeScript**
{% /table %}
```

Each row is a list, and `---` lines (or `***`, `___`) at the left edge
separate the rows: one indented under a cell is a rule in that cell. The
first row becomes the `<thead>`; start with `---` for no head. An
`{% if %}` at the left edge can hold rows, `---` included. A cell holds any Markdown: indent a cell's further lines under
its `*`, as in a list. Annotations (`.compact`, `#id`) go on the `<table>`.
Mapping `table` in `(markdoc (tags ...))` makes it your component instead.
