---
title: Framework islands
description: React, Preact, Vue, Svelte and Solid components as islands.
section: Guides
order: 11
---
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
               ("react-dom/client" . "https://esm.sh/react-dom@19/client")))
```

```scheme
(island (@ (component "Chart") (framework "react") (client "visible")
           (props ((points . #(1 4 9))))))
```

`src/islands/Chart.js` default-exports the component. On the server its
imports (`react` and so on) resolve from `node_modules`, in the browser
through the import map, so keep the versions the same. Plain JS works as
is, e.g. `htm` or `h()` calls. For JSX or `.vue` files, compile them with
your framework's tooling into an ES module in `src/islands/`.

- One `node` process renders every island of a build; set `CHEZSTRO_NODE`
  if `node` isn't on your `PATH`. Builds use `NODE_ENV=production`,
  `chezstro dev` uses `development`. What components log goes to
  `.chezstro-cache/ssr/node.log`.
- A component that throws fails the build (or shows the dev error page),
  naming the island.
- Svelte and Solid compile components differently for the server, so for
  now they need `(client "only")`.
- `(client "only")` islands don't need Node at all; their children show
  until the component mounts. A server-rendered island doesn't use its
  children: its HTML is the component's.
- Renders run one at a time, so a component that waits on something slow
  (a fetch at render time) holds up the others; one that never finishes
  holds up the build.
- Pages rendered per request render their islands every time; prerendered
  ones reuse a render with the same props within a build.
- A standalone server (`(adapter . standalone)`) rendering on-demand pages
  with framework islands needs Node and the packages where it runs:
  prerendered pages already hold their HTML.

Pages with islands get the import map as the first element of `<head>`. The
adapters are `/_chezstro/frameworks/{react,preact,vue,svelte,solid}.js`; for
server-rendered islands they hydrate (`hydrateRoot`, Preact's `hydrate`,
`createSSRApp`) instead of mounting. `props` arrive as the component's
props.
