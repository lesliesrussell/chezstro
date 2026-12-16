---
title: Fonts
description: Self-hosted fonts from Google Fonts or your own files, with preloading and a CSS variable.
section: Guides
order: 15
---

Declare fonts once in the config and use them through a CSS variable.
chezstro serves the font files from your site, so visitors' browsers never
contact a font CDN.

```scheme title="chezstro.config.ss"
((fonts . (((name . "Inter")
            (css-variable . "--font-inter")
            (provider . google)
            (weights 400 700)
            (styles normal italic)
            (subsets latin)
            (fallbacks "system-ui" "sans-serif"))
           ((name . "Brand")
            (css-variable . "--font-brand")
            (provider . local)
            (src ((path . "src/fonts/Brand.woff2") (weight . 400))
                 ((path . "src/fonts/Brand-Bold.woff2") (weight . 700)))))))
```

Put a `Font` element in the page's head, usually in a layout:

```scheme
`(head
   (Font (@ (css-variable "--font-inter") (preload #t)))
   (style "body { font-family: var(--font-inter); }"))
```

`Font` writes the `@font-face` rules and sets the variable to the font
followed by its fallbacks. With `(preload #t)` it also adds `<link
rel="preload">` for the first subset's files, so text doesn't wait for
them. A component of your own named `Font` replaces the built-in one.

| field | default | |
|---|---|---|
| `name` | required | the font family |
| `css-variable` | required | the variable `Font` sets, starting with `--` |
| `provider` | `local` | `google` or `local` |
| `weights` | `(400)` | Google: the weights to fetch |
| `styles` | `(normal)` | Google: `normal`, `italic` or both |
| `subsets` | `(latin)` | Google: which character sets to include |
| `src` | | local: `((path . "...") (weight . 400) (style . normal))` per file; `.woff2`, `.woff`, `.ttf` or `.otf` |
| `fallbacks` | `("sans-serif")` | families to fall back on; generic ones such as `system-ui` stay unquoted |
| `display` | `swap` | the `font-display` value |

- **Google fonts** are downloaded with `curl` the first time a build needs
  them and kept in `.chezstro-cache/fonts/`, so later builds work offline.
  Changing weights, styles or subsets downloads again. A variable font that
  covers several weights is written once.
- **Font files** go to `_assets/` with hashed names, so `preview` and
  `serve` send them with a year-long immutable cache.
- chezstro doesn't compute fallback metrics (`size-adjust`) the way Astro
  can, so the fallback may be a different width while the font loads.
