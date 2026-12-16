---
title: Drafts
description: Entries that only appear in dev.
section: Guides
order: 12
---
An entry whose frontmatter has `draft: true` is left out of `get-collection`
(and `get-entry`) in `chezstro build` and `preview`, and kept in `chezstro dev`.
Set `(drafts . #t)` in `chezstro.config.ss` to always include drafts, or
`(drafts . #f)` to hide them in dev as well. `(entry-draft? e)` tells you
whether an entry is a draft.
