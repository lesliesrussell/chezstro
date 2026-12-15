---
title: Introduction
description: What this site is and how it's put together.
section: Start here
order: 1
---
This is a documentation site built with chezstro, a static site generator
written in Chez Scheme. Every page in the sidebar is a Markdown file in
`src/content/docs/`.

## How a page becomes a doc

1. You write `src/content/docs/my-page.md` with a `title` in its frontmatter.
2. The schema in `src/content/config.ss` checks the frontmatter and fills in
   defaults.
3. `src/pages/docs/[slug].ss` renders one page per entry at `/docs/my-page/`.
4. The sidebar groups pages by `section` and sorts them by `order`.

## Next

Read [Writing pages](/docs/writing-pages/) to see the frontmatter fields, or
jump to [Configuration](/docs/configuration/).
