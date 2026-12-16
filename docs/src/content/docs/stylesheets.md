---
title: Stylesheets, scripts and Tailwind
description: Global stylesheets in src/styles/ (Sass, PostCSS, Tailwind) and scripts in src/scripts/ (TypeScript, npm packages), served under hashed names.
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

## Scripts

Scripts live in `src/scripts/`. `Script` links one as a module script, as a
`<script>` in an Astro component is bundled:

```ts title="src/scripts/main.ts"
import confetti from 'canvas-confetti';
import { $ } from '../lib/dom.ts';

$('#party').addEventListener('click', () => confetti());
```

```scheme
(head (Script (@ (src "main.ts"))))
```

- **Bundling:** a `.ts`, `.mts`, `.tsx` or `.jsx` file, or JavaScript that
  imports anything, is bundled with esbuild (`npm install esbuild`), npm
  packages included, into `_assets/js/main.<hash>.js`. JavaScript with no
  imports needs no Node: it's only minified, when the project has esbuild.
- **Running:** module scripts are deferred, and a script runs once per page
  however many components name it. Other attributes pass through:
  `(Script (@ (src "late.ts") (async #t)))`.
- **Shared modules:** every file in `src/scripts/` but `_partials` is built
  as a script of its own. Keep modules that scripts only import in another
  folder (`src/lib/`), or name them with `_`.
- **JSX and types:** JSX follows the [islands' setting](../framework-islands/#typescript-and-jsx),
  and types aren't checked. A script can't import CSS: link it with
  `Stylesheet`.
- **URL only:** `(script-url "main.ts")` gives the URL.

## Node and what runs where

Plain CSS needs nothing else: chezstro minifies it itself. Sass, a PostCSS config
or a Tailwind import run the sheet through Node.js with your project's own
npm packages: the same Node process that renders
[framework islands](../framework-islands/). A missing package is named in the
error, with the `npm install` that fixes it.

Every sheet in `src/styles/` and script in `src/scripts/` (but partials and
files whose names start with `.`) is processed in each build, whether a prerendered page links it or not,
so a broken sheet fails the build even when nothing links it. Pages rendered
per request link those same files, so a production server doesn't run Node
for stylesheets.

## Notes

- A relative plugin in an object-form config (`"./my-plugin.js": {}`) is
  resolved from the project folder.
- In `chezstro dev`, a change to a stylesheet in `src/styles/` (or `public/`)
  updates the page's styles without a reload. A change to a page reloads it,
  and Tailwind sees the page's new classes.
- Builds minify stylesheets (whitespace and comments only; `/*! notices */`
  stay) and scripts; `(minify . #f)` turns it off. `dev` never minifies.
- Relative `url()`s and `@import`s are not rewritten: the processed file lives
  in `_assets/css/`. Point `url()` at files in `public/` with absolute paths
  (`url(/images/bg.png)`), and combine files with Sass `@use`, Tailwind's
  `@import` or the `postcss-import` plugin.
- Files in `public/` are still served exactly as written: link them with
  `(link (@ (rel "stylesheet") (href "/old.css")))`.
- Styles that belong to one component are better as
  [scoped CSS](../scoped-css/). They aren't run through PostCSS.
- `(stylesheet-url "global.css")` gives the URL, for a `link` of your own.
