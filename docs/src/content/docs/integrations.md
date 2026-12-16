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

## Ready-made integrations

Besides `"sitemap"`, list these by name in `integrations`
(`chezstro add robots analytics` does it for you).

### robots

`"robots"` writes `robots.txt`, unless `public/` has one. With no settings
every crawler may read everything, and with `site` set (and the sitemap on)
it points at `sitemap.xml`:

```scheme
(robots . ((policies . (((user-agent . "*") (allow . "/") (disallow . ("/admin/" "/drafts/")))
                        ((user-agent . "GPTBot") (disallow . "/") (crawl-delay . 10))))
           (sitemap . #t)))
```

Each policy takes `user-agent`, `allow` and `disallow` (a path or a list),
and `crawl-delay` in seconds. Crawlers read `robots.txt` at the root of a
domain only: with a `base`, publish the file there yourself.

### analytics

`"analytics"` adds a provider's script to the `<head>` of every built page
(not in `chezstro dev`, nor in an on-demand page that returns a response of
its own):

```scheme
(analytics . ((plausible . "example.com")))   ; "a.com,b.com" for several
(analytics . ((plausible . ((domain . "example.com") (src . "https://stats.example.com/js/script.js")))))
(analytics . ((google . "G-XXXXXXX")))
(analytics . ((umami . ((website-id . "94db1cb1-...") (src . "https://cloud.umami.is/script.js")))))
(analytics . ((fathom . "ABCDEFG")))
```

No script is inline (Google's setup is `/_chezstro/gtag.js`), so under a
[Content Security Policy](../content-security-policy/) add the provider's
site to `script-resources`, keeping `'self'` (it replaces the default:
`("'self'" "https://plausible.io")`), and its collector to a `connect-src`
directive.

### RSS

`rss-feed`, for an endpoint, makes an RSS 2.0 feed as `@astrojs/rss` does.
It needs `site`. A link is a path from the site's root, made absolute with
`site` and `base` (so leave `base` out of it, unlike Astro), or a full URL.
With `(format . file)`, link to `/blog/a.html`.

```scheme title="src/pages/rss.xml.ss"
(rss-feed
  `((title . "My blog")
    (description . "Notes and news")
    (items . ,(map (lambda (p)
                     `((title . ,(entry-ref p 'title))
                       (link . ,(string-append "/blog/" (entry-slug p) "/"))
                       (pub-date . ,(entry-ref p 'date))
                       (description . ,(entry-ref p 'description))))
                   (get-collection "blog")))))
```

The feed takes `title`, `description`, `link` (`/` by default), `language`,
`items` and `custom-data` (SXML for the channel). An item takes `title` or
`description`, `link`, and optionally `pub-date` (`"YYYY-MM-DD"`, or with a
time and zone, `"2026-03-07T10:30:00+02:00"`; anything else is an error), `content`
(an HTML string or SXML, as `content:encoded`), `categories` and `author`.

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
