---
title: Integrations
description: Hooks into the config, the build and the dev server.
section: Guides
order: 14
---
An integration is a Scheme file that hooks into the config, the Markdown and HTML of every page, the build and the dev server.

```scheme
;; src/integrations/external-links.ss
(integration "external-links"
  'transform-markdown
  (lambda (nodes) (map mark-external-links nodes)))
```

```scheme
;; chezstro.config.ss
(integrations . ("src/integrations/external-links.ss" "sitemap"))
```

Each entry is either a file, evaluated in the page environment and ending in
an `integration` value, or the name of a built-in. Hooks run in list order:

| hook | called with | returns |
|---|---|---|
| `config` | the config alist | the new config alist |
| `build-start` | out-dir | — |
| `transform-markdown` | the SXML nodes of every Markdown render | nodes |
| `transform-html` | each `.html` page and its URL | html string |
| `build-done` | out-dir, `(url . file)` pages | — |
| `dev-request` | method and raw path (`chezstro dev` only) | `#f` or `(status content-type body)` |

A `config` hook may also change `integrations` or `sitemap`: the list is
loaded again, and integrations it adds get their own `config` hook. The
sitemap is the built-in `"sitemap"` integration. It's added automatically
unless you list it yourself or set `(sitemap . #f)`. An error inside a hook is
reported with the integration's name. Keep integration files under `src/` so
`chezstro dev` reloads them. `dev-request` gets no request body.

## Dev toolbar apps

An integration can add an app to the [dev toolbar](../cli/#the-dev-toolbar):
a button, and a panel its module draws in.

```scheme
(integration "tokens"
  'dev-toolbar-app '((id . "tokens") (name . "Design tokens")
                     (icon . "<svg viewBox='0 0 16 16'>...</svg>")
                     (entry . "src/toolbar/tokens.js"))
  'dev-request (lambda (method path)
                 (and (string=? path "/__tokens")
                      (list 200 "application/json" "{\"count\": 42}"))))
```

```js
// src/toolbar/tokens.js
export default {
  async init(canvas, app) {
    const { count } = await (await fetch('/__tokens')).json();
    canvas.innerHTML = `<h2>Design tokens</h2><p>${count} in use</p>`;
    app.onToggled(({ state }) => { /* the panel opened or closed */ });
    app.toggleNotification({ state: true, level: 'warning' });
  },
};
```

- `id` (lowercase letters, digits and `-`), `name` and `entry` (a `.js`
  or `.mjs` file in a folder of the project such as `src/toolbar/app.js`,
  not `src/` itself) are needed; `icon` is SVG markup or a short text, and the
  name shows when there's none. Give `'dev-toolbar-app` more than once for
  more apps.
- The toolbar imports the entry when it starts, and calls `init(canvas,
  app)`. `canvas` is the app's panel, inside the toolbar's shadow root, so
  the page's CSS doesn't reach it, and of the toolbar's only the panel's
  box, colours and font do. The entry can import
  files from its own folder and below: the dev server serves that folder's
  scripts, styles, JSON, images and fonts (no dotfiles, no symbolic links),
  so keep the app in a folder of its own. Apps start side by side; one that
  never finishes `init` holds up no other.
- `app` has `id`, `name`, `onToggled(callback)` (called with `{state}` when
  the panel opens or closes), `toggleState({state})` to open or close it, and
  `toggleNotification({state, level})`, a dot on its button (`level`:
  `info`, `warning` or `error`).
- To talk to the server, answer a `dev-request` hook and `fetch` it.
- The client router keeps the toolbar across pages: listen for
  `chezstro:page-load` on `document` to see a new page.
- An app that throws in `init` shows the error in its panel and the console.
