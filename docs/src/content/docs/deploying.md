---
title: Deploying
description: Static hosts, redirects, headers and a standalone server.
section: Guides
order: 19
---
`chezstro build` writes plain files, so `dist/` can go to any static host.
To write a host's configuration as well, name it in the config:

```scheme
(deploy . netlify)              ; or cloudflare, vercel, or a list: (netlify vercel)
```

| Target | Files in `dist/` |
|---|---|
| `netlify` | `_redirects` (rules end in `!`, so they win over the meta-refresh pages), `_headers` |
| `cloudflare` | `_redirects`, `_headers` (Cloudflare Pages) |
| `vercel` | `vercel.json`: `redirects`, `headers`, and `trailingSlash` (or `cleanUrls` with `(format . file)`) |

Redirects come from the `redirects` config. `[param]` becomes `:param`, and
`[...rest]` becomes `*`/`:splat` (or `:rest*` on Vercel). They are prefixed
with `base`, and each source is listed with and without a trailing slash.
Every target marks `_assets/*` immutable. A `_redirects` or `_headers` of
your own in `public/` is kept, and your rules go first. A `public/vercel.json`
is an error, because chezstro writes its own. On-demand pages need
`chezstro serve`, so a build that has them fails with `deploy` set.

## A standalone server

`(adapter . standalone)` makes `chezstro build` also write `dist/_server/`.
It holds the chezstro libraries, your config and `src/`, and a launcher, so
`dist/` runs on its own anywhere Chez Scheme 10 is installed. You don't need a
chezstro checkout or the project directory:

```sh
chezstro build
scp -r dist server:/srv/app
ssh server 'HOST=0.0.0.0 PORT=8080 sh /srv/app/_server/run'   # or --host / --port
```

It serves `dist/` with the production caching described under
[on-demand rendering](../on-demand-rendering/), and renders on-demand pages from the bundled sources. No server
ever serves `/_server/`. The `ssr` template turns the adapter on and ships a
`Dockerfile` (Debian trixie's `chezscheme` package) and a `.dockerignore`, so
`chezstro build && docker build -t app . && docker run -p 8080:8080 app` is the
whole deploy. `HOST` only counts when it is an IP address.

## Serverless and edge functions

Netlify Functions, Vercel Functions, Cloudflare Workers and AWS Lambda run
JavaScript (or a few other runtimes), not Chez Scheme, so chezstro has no
adapter for them. Pick by what the site needs:

- **Every page prerendered** (the default `output`): set `deploy` to
  `netlify`, `cloudflare` or `vercel` and upload `dist/` as a static site.
  Redirects and caching headers come along.
- **On-demand pages, actions, sessions or server islands**: use
  `(adapter . standalone)` on a host that runs a container or a VM, such as
  Fly.io, Google Cloud Run, Render, Railway or your own server. The `ssr`
  template's `Dockerfile` works as is on all of them.
