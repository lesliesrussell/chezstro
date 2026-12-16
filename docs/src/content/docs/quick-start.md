---
title: Quick start
description: Install Chez Scheme, make a site, and the commands you will use every day.
section: Start here
order: 1
---
Requires Chez Scheme 10 (`brew install chezscheme`; the binary may be called
`chez` or `scheme`; set `CHEZ=` to override). There are no other dependencies.

```sh
bin/chezstro new my-site      # asks for a template; --template blog -y to skip
bin/chezstro dev my-site      # http://127.0.0.1:4321, rebuild-on-save + live reload
bin/chezstro build my-site    # -> my-site/dist
bin/chezstro preview my-site  # serve dist/ as-is
bin/chezstro routes my-site   # list routes
bin/chezstro add react sitemap my-site  # edit the config for you (see below)
bin/chezstro check my-site    # audit links, anchors, alt text (exit 1 on problems)
bin/chezstro info my-site     # versions, where chezstro lives, the project's settings
bin/chezstro serve my-site    # production server: dist/ + on-demand pages
```

In a terminal, `dev` takes one-letter commands: `o` + enter opens the browser,
`r` rebuilds now, `q` quits, `h` lists them. They are off when `dev` runs as a
background job or with `--no-hotkeys`. `dev --open` opens the browser when the
server starts.

`check` builds into a scratch directory, which it then deletes, and leaves
`dist/` alone. Schema and page errors fail it, just as they fail a build. It
then reports:
- internal `href` / `src` / `srcset` targets the build didn't emit (it
  understands `base`, relative URLs, absolute URLs on your `site`, and
  redirects)
- `#fragment` links to ids that don't exist on the target page
- `<img>` without `alt` (`alt=""` is fine for decorative images)
- duplicate ids

`dev`, `preview` and `serve` take `--port` and `--host`. Without them they
read the `PORT` and `HOST` environment variables, as container platforms
expect, and fall back to 4321 and 127.0.0.1. `HOST` only counts when it is an
IP address, because some shells export it as the machine name. IPv6 addresses
work too: `--host ::1` for loopback, or `--host ::` for every interface, which
also accepts IPv4 clients.

The output directory is deleted and rebuilt on every build. To protect your
files, chezstro only deletes a directory it created, marked by a
`.chezstro-output` file. It refuses `out-dir` values inside `src/` or `public/`,
or ones that point at an existing file.
