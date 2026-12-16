---
title: Prefetch
description: Fetch the pages links point to before the click, on hover, tap, in view or at load.
section: Guides
order: 12
---
Prefetching loads a page before the visitor clicks its link, so the
navigation feels instant. Turn it on in the config:

```scheme title="chezstro.config.ss"
((prefetch . #t))
```

Then mark the links worth fetching early:

```scheme
(a (@ (href "/about/") (data-prefetch "")) "About")            ; the default: hover
(a (@ (href "/pricing/") (data-prefetch "viewport")) "Pricing")
```

| `data-prefetch` | The page is fetched |
|---|---|
| `""` | with the default strategy |
| `"hover"` | when the pointer rests on the link (80 ms) or it gets focus |
| `"tap"` | when the link is pressed, just before the click |
| `"viewport"` | when the link scrolls into view |
| `"load"` | once the page has loaded, when the browser is idle |
| `"false"` | never, even with `prefetch-all` |

To prefetch every same-site link, and to choose the default:

```scheme title="chezstro.config.ss"
((prefetch . ((prefetch-all . #t) (default-strategy . "viewport"))))
```

## From a script

```js
import { prefetch } from '/_chezstro/prefetch.js';
prefetch('/checkout/');
prefetch('/big-page/', { ignoreSlowConnection: true });
```

## Notes

- Each page is fetched once, into the browser's HTTP cache, with
  `<link rel="prefetch">` (or a low-priority `fetch` in browsers without it).
  Links to other sites, `target="_blank"` and `download` links are skipped.
- Nothing is prefetched for visitors on a slow connection or with data saver
  on, unless a script passes `ignoreSlowConnection`.
- Pages with the [client router](../view-transitions/) prefetch through it, on
  hover, so they don't load this script.
- Links added to the page later are picked up.
- With `(base . "/docs/")`, the script lives at `/docs/_chezstro/prefetch.js`.
