---
title: View transitions
description: Animated page changes, with or without a client router.
section: Guides
order: 12
---
Add `ViewTransitions` to a layout's `<head>` to animate between pages.

```scheme
(head ... (ViewTransitions (@ (router #t))))
...
`(h1 (@ (transition-name ,(string-append "title-" slug))) ,title)
```

`(ViewTransitions)` adds `@view-transition { navigation: auto }` (turned off
when the user prefers reduced motion). Browsers that support cross-document
view transitions then animate between pages, with no JavaScript.

`(router #t)` also links the ~3 KB `/_chezstro/router.js`:
- **Navigation:** same-origin link clicks fetch the next page and swap it in
  inside `document.startViewTransition`, merging `<head>` and keeping history,
  hashes and scroll.
- **Prefetch:** links are fetched on hover or focus.
- **Persistence:** elements with `transition-persist` move into the new page
  intact.
- **Islands:** those the new page doesn't keep are unmounted (React's root,
  Vue's app, a Solid island's effects, a Scheme island's listeners, or what
  a plain island's function returned); persisted islands stay mounted.
- **Fallback:** it does a normal page load for non-HTML targets, other
  origins, `data-chz-reload` links, errors, or pages that don't include the
  router.
- **Events:** `chezstro:before-navigate` and `chezstro:page-load` fire on
  `document`.

Inline scripts in the new page run after each navigation. External module
scripts (`<script type="module" src>`) run only once per document, as
browsers never re-execute a module URL. Use `chezstro:page-load` for per-page
setup. Back and forward restore each page's scroll position.

`transition-name` sets `view-transition-name`, so matching elements on the
two pages morph into each other. Customise the animation with
`::view-transition-old(name)` / `::view-transition-new(name)` CSS.
