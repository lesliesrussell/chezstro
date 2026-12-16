# chezstro documentation

The chezstro docs, built with chezstro from the `docs` template. Pages are
Markdown files in `src/content/docs/`; each names its sidebar section and
order in its frontmatter, and `sections` in `chezstro.config.ss` orders the
sections.

From the repository root:

```sh
just docs-dev     # serve with live reload on http://127.0.0.1:4321
just docs-build   # build into docs/dist
just docs-check   # broken links, missing anchors, alt text
```

When you change a feature, update its page here and the README together.
