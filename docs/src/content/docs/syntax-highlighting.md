---
title: Syntax highlighting
description: Code highlighted at build time, with themes.
section: Guides
order: 10
---
Fenced code blocks are highlighted at build time, with no client JavaScript.

````md
```js {2,4-5} title="src/app.js"
...
```
````

- **Fence options:** `{2,4-5}` marks lines, and `title=` adds a caption.
- **Languages:** Scheme/Racket/Lisp, JS/TS/JSX, JSON, CSS, HTML/XML/SVG,
  shell, Python, Rust, Go, C/C++, Java-family, YAML/TOML and diff. Any other
  language renders as plain text.
- **Themes:** chosen with `(code-theme . "ember")` in the config: `ember`
  (dark), `paper` (light), `auto` (follows the OS setting), or `none` to style
  the token classes (`.chz-code .k`, `.s`, `.c`, ...) yourself. The theme CSS
  is only added to pages that contain code.
- **Off switch:** `(highlight . #f)` turns highlighting off.
- **In pages:** use `(Code (@ (lang "scheme") (code ,src) (meta "{2}")))`, or
  `(code-block src "scheme")` / `(highlight-code src "scheme")` for the raw
  token list.
