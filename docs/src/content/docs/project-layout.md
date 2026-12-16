---
title: Project layout
description: Where things live in a chezstro project.
section: Start here
order: 3
---
A chezstro project is a directory with a config file and a `src/` tree:

```
chezstro.config.ss     ((site . "https://example.com") (base . "/") (out-dir . "dist") (format . directory))
public/                copied verbatim
src/pages/             file-based routes
src/layouts/           components (loaded before pages)
src/components/        components (loaded before pages)
src/content/           content collections; config.ss holds schemas
src/islands/           client JS for islands
src/assets/            images processed by Image / Picture
src/styles/            stylesheets linked with Stylesheet (Sass, PostCSS, Tailwind)
src/scripts/           scripts linked with Script (TypeScript, npm packages)
src/middleware.ss      (define (on-request next) ...): runs around every page
src/actions.ss         (define-action 'name schema handler): server functions
```
