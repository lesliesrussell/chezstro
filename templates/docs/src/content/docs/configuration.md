---
title: Configuration
description: The keys in chezstro.config.ss that this site uses.
section: Reference
order: 1
---
## Site keys

```scheme title="chezstro.config.ss"
((title . "My docs")
 (site . "https://example.com")
 (base . "/")
 (code-theme . "auto")
 (sections . ("Start here" "Guides" "Reference")))
```

- `title` names the site in the header and the browser tab.
- `site` is your public URL. With it set, chezstro writes `sitemap.xml`.
- `base` is the path the site is served under. Use `href` in pages so links
  follow it.
- `code-theme` is `ember`, `paper`, `auto` or `none`.
- `sections` orders the sidebar groups. It's read by `src/components/Sidebar.ss`.

## Checking the site

Run `chezstro check` before you publish. It reports broken links, missing
`#anchors` and images without alt text.
