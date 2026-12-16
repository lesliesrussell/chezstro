---
title: Developing chezstro
description: Working on chezstro itself.
section: Reference
order: 3
---
```sh
just test        # all tests; `just test markdown` filters by group
just lint        # compile all libraries; any warning fails
just check-site  # chezstro check on the example
just check       # lint, test, check-site, build the example
just dev         # serve examples/blog
```

Known limits: the server has a 2 s read timeout per request head, and IPv6
zone ids (`fe80::1%en0`) are not supported. Nested CSS rules (`a { &:hover {} }`) are not scoped inside the block. Scoped styles are
combined into one sheet, so put `@import` in `public/` CSS instead. Without
ImageMagick, JPEGs with EXIF rotation are served unresized, because `cwebp`
and `sips` don't rotate pixels.
