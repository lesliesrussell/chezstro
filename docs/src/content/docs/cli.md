---
title: Command line
description: Every chezstro command and option.
section: Reference
order: 2
---
Commands that work on a project take its directory after the command, and
use the current directory without one. `new` takes the directory to create,
and asks for it in a terminal.

| Command | |
|---|---|
| `chezstro new [dir] [options]` | create a project; asks questions in a terminal |
| `chezstro build [dir]` | build the site into `dist/` |
| `chezstro dev [dir] [options]` | serve with rebuild-on-save and live reload ([CSS and islands hot-swap](#hot-css-and-islands)) |
| `chezstro preview [dir] [options]` | serve the built `dist/`, and on-demand pages |
| `chezstro serve [dir] [options]` | the production server; the same as `preview` |
| `chezstro add <name>... [dir]` | set up `sitemap`, `tailwind`, `react`, `preact`, `vue`, `svelte`, `solid`, or a `src/integrations/*.ss` file |
| `chezstro routes [dir]` | list the routes in `src/pages/` |
| `chezstro check [dir]` | read the source for undefined names and unknown component props, then build into a scratch directory and report broken links, missing anchors and missing alt text ([more](#what-check-reads)) |
| `chezstro info [dir]` | versions, the install location and the project's settings |
| `chezstro version`, `--version` | the version |
| `chezstro help`, `-h`, `--help` | the usage text |

Every command exits with status 1 when it fails, so `build` and `check` work
in CI: `check` fails on any problem it reports.

## Options for `new`

| Option | |
|---|---|
| `--template <t>` | `basics` (default), `blog`, `docs`, `minimal`, `ssr`; a directory; or a git repository: `user/repo[/sub/dir][#ref]`, `github:`, `gitlab:`, `bitbucket:`, or an `https://`, `ssh://`, `git@` or `file://` URL |
| `--title <s>` | the site title (default: from the directory name) |
| `--git`, `--no-git` | create a git repository with a first commit, or don't |
| `-y`, `--yes` | accept every default without asking |
| `--dry-run` | list the files that would be created |
| `--no-ai` | don't write `AGENTS.md` |
| `--add <name>` | run `chezstro add` afterwards (repeatable) |

See [Creating a project](../creating-a-project/) for more.

## Options for `dev`, `preview` and `serve`

| Option | |
|---|---|
| `--port <n>` | the port (default: `$PORT`, else 4321) |
| `--host <ip>` | the address to bind (default: `$HOST` when it is an IP address, else 127.0.0.1); IPv6 works too: `::1`, `::` |
| `--open` | (`dev`) open the browser once the server is up |
| `--no-hotkeys` | (`dev`) don't read commands from the terminal |

In a terminal, `dev` takes one-letter commands: `o` and Enter opens the
browser, `r` rebuilds, `q` quits and `h` lists them.

`dev` builds into `.chezstro-cache/dev/`, never your `dist/`: what `chezstro
build` made (no drafts, its CSP, its server bundle) stays as it was, for
`preview` and deploys.

## The dev toolbar

HTML pages that `dev` renders (built or on demand, not endpoints, error
fallbacks or streamed responses) get a small toolbar at the bottom of the
window; builds never do:

- **Islands** outlines every client island (with its `client` directive)
  and every server island still loading, and lists them.
- **Audit** checks the page with Astro's dev toolbar rules, and outlines
  what it finds. Click an entry to scroll to it. These checks are a start,
  not a full accessibility review.
  - **Accessibility:**
    - missing `alt`, `href`, `lang` or `title`
    - headings and links with no text
    - unknown, redundant or misused ARIA roles and attributes, and roles
      missing the states they need
    - `accesskey`, `autofocus` and positive `tabindex`
    - labels with no control, and videos without captions
    - `<marquee>`, a loose `figcaption`, and `href="#"`
    - chezstro's own checks: buttons, form fields and image buttons with
      no name, a missing `<title>`, skipped heading levels and more than
      one `h1`
  - **Performance:**
    - images over 20 KB that don't use the `Image` component
    - `loading` that doesn't match where an image or iframe sits: lazy
      above the fold, eager below it
    - GIFs over 100 KB
    - islands that took over 500 ms to render on the server or to hydrate,
      both timed in dev
- **Info** shows the page's source file (for a route generated from a
  collection, its `[slug]` file) and whether it was rendered at build time
  or on demand.

`×` hides it in this browser; `chezstroToolbar()` in the console brings it
back. `(dev-toolbar . #f)` in the config turns it off. Integrations can add
[apps](../integrations/#dev-toolbar-apps) to it.

## Hot CSS and islands

When a save changes only `.css` files, `dev` doesn't reload the page: it
fetches the page again and swaps its stylesheets and `<style>` elements,
so scroll position, form input and island state stay.

When a save changes only islands in `src/islands/`, the page stays too:
every island on it is unmounted and mounted again from its new module, so
the rest of the page keeps its state, and the islands start afresh. An
island that hasn't hydrated yet (`visible`, `idle`, `media`) gets the new
module when it does. A helper in a subfolder (`src/islands/lib/format.ts`)
counts when no `.js` or `.mjs` file sits at the top of `src/islands/`
(compiled islands are bundled with their helpers; plain ones import them
as they are); otherwise a helper's change reloads the page, and so does a
change to a top-level `.js` file another one imports. A plain island can
return a function from its default export, called to clean up before it's
mounted again; it should also remove any listener it added to its element,
which stays.

Any other change (a page, component, layout, config, script, a new or
deleted island) reloads the page as before, and so does a build error.
CSS under `src/islands/` reloads too. Only stylesheets in the page's `<head>` are swapped: if a page
reads a `.css` file into its body, reload to see that part change.

## What `check` reads

Before building, `chezstro check` reads the `.ss` files in `src/pages/`,
`src/components/` and `src/layouts/` without running them, and reports:

- names used but never defined, which would fail only when the page
  renders: `` `lenght` isn't defined (did you mean `length`?) ``
- props a component doesn't declare: ``Card has no prop `titel` (did you
  mean `title`?) (its props: title href)``. A component whose body reads
  `props` itself may take anything, so it isn't checked; nor are
  attributes spliced in with `,@`, or components a file defines itself.

When a mistake stops a page from rendering, these are reported along
with the build error. Files the build skips (`_` and dot files) aren't
read. A mistake at the top level of a component, layout or the config
stops `check` before it can read anything, as it stops the build.

## Environment

| Variable | |
|---|---|
| `CHEZ` | the Chez Scheme binary, when it isn't on PATH as `chez`, `scheme` or `chezscheme` |
| `PORT`, `HOST` | defaults for `--port` and `--host` |
