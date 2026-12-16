---
title: Developing chezstro
description: Working on chezstro itself.
section: Reference
order: 5
---
To work on chezstro itself, clone the repository and use its justfile. The documentation you are reading is the chezstro site in `docs/`.

```sh
just test        # all tests; `just test markdown` filters by group
just lint        # compile all libraries; any warning fails
just check-site  # chezstro check on the example
just check       # lint, test, check-site, docs-check, build the example
just dev         # serve examples/blog
just docs-dev    # serve this documentation site
just docs-check  # its links and anchors
```
