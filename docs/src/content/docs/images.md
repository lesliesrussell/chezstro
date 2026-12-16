---
title: Images
description: Resized, converted images with Image and Picture.
section: Guides
order: 7
---
Put images in `src/assets/` and use `Image` or `Picture`: chezstro resizes them, converts them to modern formats and sets their size.

```scheme
`(Picture (@ (src "dusk.jpg") (alt "Dusk over hills") (width 800) (widths (480 800 1200))))
```

`Image` and `Picture` are built-in components for files in `src/assets/`.

- **Dimensions:** read from the file headers (PNG, JPEG including EXIF
  rotation, GIF, WebP, SVG). Every `<img>` gets `width` and `height` for its
  display size, so the page doesn't shift as images load.
- **Variants:** each width in `widths` becomes a resized variant in a `srcset`.
  `sizes` defaults to `(min-width: Wpx) Wpx, 100vw`. Widths larger than the
  original are dropped.
- **Formats:** `Image` writes WebP when it can (`(format "avif")` and others are
  allowed). `Picture` adds `<source>` elements for `(formats ("avif" "webp"))`
  and falls back to the original format.
- **Defaults:** images get `loading="lazy"` and `decoding="async"`. Your own
  attributes (`class`, `loading`, ...) take precedence.
- **Output:** files are content-hashed, as in `dist/_assets/dusk.3knroetu.800w.webp`.
- **Paths:** paths starting with `/` (files in `public/`) and remote URLs are not
  processed. Local ones still get their dimensions.
- **Tools:** encoding uses the first tool that can do the job: ImageMagick
  (`magick`/`convert`), `cwebp` for WebP, or macOS `sips` for JPEG/PNG/AVIF.
  Results are cached in `.chezstro-cache/images/`, so rebuilds stay fast. With
  no suitable tool, chezstro serves the original and prints a warning. Set
  `CHEZSTRO_IMAGE_TOOLS=none` to force that.
- **Missing `alt`:** the build fails. Use `(alt "")` for decorative images.

Without ImageMagick, JPEGs with EXIF rotation are served unresized, because
`cwebp` and `sips` don't rotate pixels.
