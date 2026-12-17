---
title: Quick start
description: Install Chez Scheme, make a site, and the commands you will use every day.
section: Start here
order: 1
---
## Install

With Homebrew:

```sh
brew install lesliesrussell/chezstro/chezstro
chezstro --version
```

The formula installs Chez Scheme 10 along with chezstro, plus libsodium (for
[server islands](../server-islands/)) and webp (for [images](../images/)).

From source, chezstro needs Chez Scheme 10 and nothing else:

```sh
brew install chezscheme          # or your package manager; the binary may be chez or scheme
git clone https://github.com/lesliesrussell/chezstro.git
ln -s "$PWD/chezstro/bin/chezstro" ~/.local/bin/chezstro   # any directory on PATH
chezstro --version
```

The launcher follows the link to find its libraries, so chezstro can live
anywhere. Set `CHEZ=/path/to/scheme` if Chez Scheme isn't on PATH under one
of its usual names. The examples below run `bin/chezstro` from the clone;
with the link in place, plain `chezstro` works the same.

## Try it

```sh
bin/chezstro new my-site      # asks for a template; --template blog -y to skip
bin/chezstro dev my-site      # http://127.0.0.1:4321, rebuild-on-save + live reload
bin/chezstro build my-site    # -> my-site/dist
bin/chezstro preview my-site  # serve dist/ as-is
bin/chezstro routes my-site   # list routes
bin/chezstro add react sitemap my-site  # edit the config for you
bin/chezstro check my-site    # audit links, anchors, alt text (exit 1 on problems)
bin/chezstro info my-site     # versions, where chezstro lives, the project's settings
bin/chezstro serve my-site    # production server: dist/ + on-demand pages
```

In a terminal, `dev` takes one-letter commands: `o` + enter opens the browser,
`r` rebuilds now, `q` quits, `h` lists them. They work whenever `dev` is the
terminal's foreground job, so `chezstro dev &` followed by `fg` works too;
`--no-hotkeys` turns them off. `dev --open` opens the browser when the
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
