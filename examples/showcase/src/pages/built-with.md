---
title: How this site is built
summary: Every feature of chezstro, in one loud festival site.
kicker: Under the hood
layout: Article
---
This site is chezstro's showcase. Each part of it uses a different feature; here's the map.

## Pages and routes

- **Scheme pages** (`.ss`) like the [home page](/), Markdown (this page), [MDX](/about/) and
  [Markdoc](/faq/), and an [HTML file](/legacy/) served as written.
- **Dynamic routes**: [one page per act](/lineup/neon-vultures/), [paginated news](/news/).
- **Endpoints**: the [RSS feed](/rss.xml), a [JSON lineup](/api/lineup.json), and on demand,
  [one act as JSON](/api/acts/lambda-lambda.json) and a streamed event feed.
- **Redirects** from the config: [/tix](/tix) goes to tickets.
- **i18n**: [en français](/fr/), with English for pages that aren't translated.

## Content

Collections from Markdown, a JSON file, a Scheme file, a glob of JSON files, a procedure
with a cache, and a **live** collection read per request on the [live page](/live/).
References tie sets to acts and stages, and posts to the crew.

```scheme title="src/content/config.ss" {3}
(define-collection sets
  (loader (file "data/sets.ss"))
  (artist (reference artists))
  (stage (reference stages)))
```

## Islands, in every framework

| Island | Framework | Directive |
|---|---|---|
| Countdown | plain TypeScript, with a Scheme server render | `load` |
| LineupFilter | React (TSX) | `visible` |
| Applause | Preact (JSX) | `visible`, `idle` |
| SongRequest | Vue (render functions) | `idle` |
| SetPlanner | Svelte 5 | `load` |
| LiveMeter | Solid (TSX) | `visible` |
| FatePicker | **Scheme**, in the browser through chez-wasm | `visible` |
| MobileMenu | plain JS | `media` |
| Visualizer | plain JS | `only` |

The cart badge in the header is a **server island**: the page is static, the badge is
rendered per visitor with encrypted props.

## Server

Tickets use an **action** from a form and a **session** for the cart; [backstage](/backstage/)
is guarded by **middleware**; the live page streams **server-sent events**.

```diff
- (define prerender #t)
+ (define prerender #f)   ; rendered for every request
```

## The rest

Tailwind and Sass stylesheets, a TypeScript page script with an npm package, self-hosted
Google fonts, resized AVIF and WebP images, view transitions with the client router,
prefetching, a Content Security Policy, robots.txt, a sitemap, Plausible analytics, typed
environment variables, a custom integration with a dev toolbar app, and the Container API
(`tools/ticket-email.ss`).
