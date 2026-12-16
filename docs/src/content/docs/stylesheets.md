---
title: Stylesheets and Tailwind
description: Global stylesheets in src/styles/, processed with Sass, PostCSS or Tailwind and served under hashed names.
section: Guides
order: 2
---
Global stylesheets live in `src/styles/`. Link one in a layout's head with
`Stylesheet`, as you would import a CSS file in an Astro layout:

```scheme title="src/layouts/Base.ss"
(define-component (Base title)
  `(html (head (title ,title)
               (Stylesheet (@ (src "global.css"))))
         (body (slot))))
```

chezstro writes the processed sheet to `_assets/css/global.<hash>.css` and
links it. The name changes whenever the content does, so the file is served
as immutable and browsers never keep a stale copy. Other attributes pass
through: `(Stylesheet (@ (src "print.css") (media "print")))`.

## Tailwind

```sh
chezstro add tailwind
npm install tailwindcss @tailwindcss/postcss
```

`add` writes `src/styles/global.css` with `@import "tailwindcss";`, which is
all Tailwind 4 needs. Link it with `(Stylesheet (@ (src "global.css")))` and
use classes anywhere:

```scheme
`(button (@ (class "rounded bg-sky-600 px-4 py-2 text-white")) "Save")
```

Tailwind finds the classes by reading your project's files, `.ss` pages and
components included, so only the classes you use are in the output. Write
each class name out whole: Tailwind can't see a name built from pieces
(`(string-append "bg-" color "-600")`).

## Sass and PostCSS

- **Sass:** a `.scss` or `.sass` file is compiled with the `sass` package
  (`npm install sass`). Partials (`_mixins.scss`) are only used through
  `@use`; `Stylesheet` refuses them, and they're never processed alone.
- **PostCSS:** with a `postcss.config.mjs` (or `.js`, `.cjs`) in the project,
  every sheet goes through its plugins, in either form:

  ```js title="postcss.config.mjs"
  export default { plugins: { "@tailwindcss/postcss": {}, autoprefixer: {} } };
  ```

  With a config of your own, list Tailwind's plugin in it too, if you use it.

## Node and what runs where

Plain CSS is copied as written and needs nothing else. Sass, a PostCSS config
or a Tailwind import run the sheet through Node.js with your project's own
npm packages: the same Node process that renders
[framework islands](../framework-islands/). A missing package is named in the
error, with the `npm install` that fixes it.

Every sheet in `src/styles/` (but partials and files whose names start with
`.`) is processed in each build, whether a prerendered page links it or not,
so a broken sheet fails the build even when nothing links it. Pages rendered
per request link those same files, so a production server doesn't run Node
for stylesheets.

## Notes

- A relative plugin in an object-form config (`"./my-plugin.js": {}`) is
  resolved from the project folder.
- In `chezstro dev`, a change to a stylesheet in `src/styles/` (or `public/`)
  updates the page's styles without a reload. A change to a page reloads it,
  and Tailwind sees the page's new classes.
- Relative `url()`s and `@import`s are not rewritten: the processed file lives
  in `_assets/css/`. Point `url()` at files in `public/` with absolute paths
  (`url(/images/bg.png)`), and combine files with Sass `@use`, Tailwind's
  `@import` or the `postcss-import` plugin.
- Files in `public/` are still served exactly as written: link them with
  `(link (@ (rel "stylesheet") (href "/old.css")))`.
- Styles that belong to one component are better as
  [scoped CSS](../scoped-css/). They aren't run through PostCSS.
- `(stylesheet-url "global.css")` gives the URL, for a `link` of your own.
