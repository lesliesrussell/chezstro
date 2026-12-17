---
title: Framework islands
description: React, Preact, Vue, Svelte and Solid components as islands.
section: Guides
order: 11
---
Islands can also be written in Scheme: see [Scheme islands](/docs/scheme-islands/).

You can use React, Preact, Vue, Svelte or Solid components as islands, and
they work as in Astro: React, Preact and Vue components render to HTML on
the server, at build time or per request, and then hydrate in the browser
according to their `client` directive.

| Astro | chezstro |
|---|---|
| `<Chart client:visible />` (`load`, `idle`, `media` too) | `(island (@ (component "Chart") (framework "react") (client "visible")))`: rendered on the server, hydrated when visible |
| `<Chart />` | no `client`: rendered on the server as static HTML, no JavaScript |
| `<Chart client:only="react" />` | `(client "only")`: rendered in the browser only |

Rendering on the server needs [Node.js](https://nodejs.org) and the
framework's packages installed in the project, as Astro does:

```sh
npm install react react-dom                 # React
npm install preact preact-render-to-string  # Preact
npm install vue                             # Vue
```

The browser gets the same packages through the import map (`chezstro add
react` writes it):

```scheme
;; chezstro.config.ss: where the browser gets each package
(import-map . (("react" . "https://esm.sh/react@19")
               ("react-dom/client" . "https://esm.sh/react-dom@19/client")
               ("react/jsx-runtime" . "https://esm.sh/react@19/jsx-runtime")))
```

```scheme
(island (@ (component "Chart") (framework "react") (client "visible")
           (props ((points . #(1 4 9))))))
```

`src/islands/Chart.js` default-exports the component. On the server its
imports (`react` and so on) resolve from `node_modules`, in the browser
through the import map, so keep the versions the same. Plain JS works as
is, e.g. `htm` or `h()` calls.

## TypeScript and JSX

Write the component as `Chart.tsx` (or `.ts`, `.jsx`) and install esbuild:

```sh
npm install esbuild
```

```tsx title="src/islands/Chart.tsx"
import { useState } from 'react';
import { scale } from './lib/scale.ts';

export default function Chart({ points }: { points: number[] }) {
  const [zoom, setZoom] = useState(1);
  return <svg onClick={() => setZoom(zoom * 2)}>{/* ... */}</svg>;
}
```

- **Compilation:** chezstro compiles it with esbuild, in the same Node
  process. The browser loads it as `_islands/Chart.js`, and the server
  renders from the same file.
- **Imports:** the island's own imports (`./lib/scale.ts`) are bundled in.
  npm packages stay imports, resolved by the import map and `node_modules`
  as above, so every island shares one copy of the framework.
- **chezstro's own modules:** an island (or a script) can import
  `/_chezstro/actions.js`, `/_chezstro/env.js` and `/_chezstro/prefetch.js`,
  with `base` in front when there is one (`/docs/_chezstro/env.js`); they
  stay imports, as on the site. While an island renders on the server,
  `env.js` gives the same client variables, `prefetch` does nothing, and an
  action called then fails: call actions from event handlers or effects.
  Each is there only when the site serves it (`env.js` with client
  variables, `actions.js` with `src/actions.ss`, `prefetch.js` with
  `prefetch` on), so in an island rendered on the server, an import the
  browser would get a 404 for fails, as does one without the site's `base`
  (a `(client "only")` island or a script isn't checked). Other `_chezstro/` modules
  have no server version: an island that imports one needs `(client "only")`.
- **JSX:** uses the automatic runtime, so the import map also needs
  `react/jsx-runtime` (`chezstro add react` adds it) or `preact/jsx-runtime`.
  JSX is React's unless the import map has Preact and not React. Set
  `(jsx-import-source . "preact")` in the config, or `jsx`/`jsxImportSource`
  in a `tsconfig.json`, to choose. With React and Preact islands side by
  side, start a file with `/** @jsxImportSource preact */` to choose for
  that file alone. A build fails if an island needs `react/jsx-runtime` (or
  Preact's) and the import map has `react` without it.
- **Types:** not checked, as in Astro's build: run `tsc --noEmit` for that.
- **One source per island:** `Chart.js` and `Chart.tsx` together are an
  error. Files in subfolders and `.d.ts` files are helpers, never islands.
- **CSS:** an island can't `import './chart.css'`. Put the styles in
  `src/styles/` and link them with [`Stylesheet`](../stylesheets/), or use
  [scoped CSS](../scoped-css/) in a Scheme component.
- **Svelte and Solid:** `src/islands/Counter.svelte`, or a `.jsx`/`.tsx`
  island that imports `solid-js`, is compiled twice in Node: for the
  browser, hydrating, and for the server, which renders it as for React.
  Svelte needs `npm install svelte esbuild`; Solid needs `npm install
  solid-js babel-preset-solid @babel/core@7 esbuild`. A Svelte component's
  `<style>` goes in the page's `<head>`, in a `<style>` with Svelte's id
  for it, so hydrating finds it there and doesn't add it again (from a
  [server island](../server-islands/) too, whose loader moves it to the
  head). These come after the page's other component styles. The import map needs `svelte/` (or
  `solid-js/`) as well, for the subpaths their compilers import, and its
  versions should match `node_modules`: `chezstro add svelte` adds both
  entries, and a build names any import the map lacks. Prefixes reach
  Svelte's `$props.id()` and Solid's hydration keys as React's `useId`.
  Solid renders with `renderToStringAsync`, so resources in `<Suspense>`
  arrive in the HTML and hydrate without fetching again. A Solid island's
  JSX children are Solid's even when they import nothing (keep them in a
  subfolder, `src/islands/ui/Label.jsx`: a file at the top is an island of
  its own); `.svelte.js` and
  `.svelte.ts` modules (runes) compile with Svelte too. Under a
  [Content Security Policy](../content-security-policy/), a `(client
  "only")` Svelte island loses its styles, which Svelte adds at run time:
  render it on the server instead, whose styles are in the page.
- **`.vue` files:** they need Vue's compiler. Build them into an ES module
  in `src/islands/` with Vue's tooling.

- **`useId`:** each React island gets its own id prefix, in its `prefix`
  attribute (`rt76a-0-`: the page's URL hashed, then a count), used on the
  server and when it hydrates. Two islands' `useId` ids don't collide on
  one page, nor when the router carries an island to another page; a
  server island's islands count from its own place on the page.
- One `node` process renders every island of a build; set `CHEZSTRO_NODE`
  if `node` isn't on your `PATH`. Builds use `NODE_ENV=production`,
  `chezstro dev` uses `development`. What components log goes to
  `.chezstro-cache/ssr/node.log`.
- **Time limit:** a render, or a stylesheet or script build, that takes longer
  than `(node-timeout . 60)` seconds is stopped. The build fails with a
  message naming it (`chezstro dev` shows it on the error page; `serve`
  logs it and answers 500), and the next request starts a fresh `node`.
  Each request's clock starts when its turn comes, so requests queued
  behind a stuck one wait for it first. Set `(node-timeout . #f)` for no
  limit.
- A component that throws fails the build (or shows the dev error page),
  naming the island.
- A precompiled `.js` Svelte or Solid island can't render on the server:
  give it `(client "only")`.
- `(client "only")` islands don't need Node to render (a `.svelte`, `.ts`
  or `.tsx` one is still compiled in Node); their children show
  until the component mounts. A server-rendered island doesn't use its
  children: its HTML is the component's.
- Renders run one at a time, so a component that waits on something slow
  (a fetch at render time) holds up the others; one that never finishes
  is stopped at the time limit (above).
- Pages rendered per request render their islands every time; prerendered
  ones reuse a render with the same props (and prefix) within a build.
- A standalone server (`(adapter . standalone)`) rendering on-demand pages
  with framework islands needs Node and the packages where it runs:
  prerendered pages already hold their HTML.

Pages with islands get the import map as the first element of `<head>`. The
adapters are `/_chezstro/frameworks/{react,preact,vue,svelte,solid}.js`; for
server-rendered islands they hydrate (`hydrateRoot`, Preact's `hydrate`,
`createSSRApp`, Svelte's and Solid's `hydrate`) instead of mounting. `props` arrive as the component's
props.
