---
title: Framework islands
description: React, Preact, Vue, Svelte and Solid components as islands.
section: Guides
order: 11
---
You can mount React, Preact, Vue, Svelte or Solid components as islands. They
are rendered on the client only: chezstro has no JavaScript runtime, so it
can't server-render them, and the island's children show until the
component mounts.

```scheme
;; chezstro.config.ss: where the browser gets each package
(import-map . (("react" . "https://esm.sh/react@19")
               ("react-dom/client" . "https://esm.sh/react-dom@19/client")))
```

```scheme
(island (@ (component "Chart") (framework "react") (client "visible")
           (props ((points . #(1 4 9)))))
  (p "Loading chart…"))
```

`src/islands/Chart.js` default-exports the component, and its imports
(`react` and so on) resolve through the import map. Plain JS works as is,
e.g. `htm` or `h()` calls. For JSX or `.vue`/`.svelte` files, compile them
with your framework's tooling into an ES module in `src/islands/`.

Pages get the import map as the first element of `<head>`. The adapters are
`/_chezstro/frameworks/{react,preact,vue,svelte,solid}.js`, and `props`
arrive as the component's props. Every `client` directive works; an empty
`visible` island hydrates when its position scrolls into view.
