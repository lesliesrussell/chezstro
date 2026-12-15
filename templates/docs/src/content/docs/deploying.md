---
title: Deploying
description: Build once, upload dist/ anywhere that serves files.
section: Guides
order: 1
---
## Build

```sh
chezstro build
```

The site is written to `dist/`. Every page is plain HTML, so any static host
works: GitHub Pages, Netlify, Cloudflare Pages, an S3 bucket, or nginx.

## Preview

```sh
chezstro preview
```

serves `dist/` exactly as it was built, so you can click around before you
upload.

## Serving under a sub-path

If the site lives at `https://example.com/docs/`, set `(base . "/docs")` in the
config and rebuild.
