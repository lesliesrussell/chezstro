---
title: Islands
description: Interactive JavaScript only where a page asks for it.
section: Guides
order: 10
---
An island is a piece of interactive JavaScript in an otherwise static page. Only pages that contain one load the island runtime.

```scheme
`(island (@ (component "Counter") (client "visible") (props ((start . 3)))))
```

renders `<chez-island component="Counter" client="visible" props='{"start":3}'>`.
If a Scheme component called `Counter` exists, it is server-rendered inside the
island (SSR plus hydration). `src/islands/Counter.js` exports
`default function (element, props)`. The ~1 KB island runtime is linked only on
pages that contain an island. `client` is one of `load`, `idle`, `visible`,
`media` (with `(media "(max-width: 600px)")`) or `only` (no server render). An
island's own children are its content until the script runs; a plain
island's script replaces them itself when it should (`element.textContent = ''`).
[Framework islands](../framework-islands/) render React, Preact and Vue
components on the server too. An island can also be `Counter.ts` (or `.tsx`,
`.jsx`), compiled with esbuild: see
[TypeScript and JSX](../framework-islands/#typescript-and-jsx).
