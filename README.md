# chezstro

An [Astro](https://astro.build)-style static site generator written in
[Chez Scheme](https://cisco.github.io/ChezScheme/). Pages are S-expressions,
components are procedures, and pages ship **zero JavaScript** unless they use an
interactive island.

[![CI](https://github.com/lesliesrussell/chezstro/actions/workflows/ci.yml/badge.svg)](https://github.com/lesliesrussell/chezstro/actions/workflows/ci.yml)

The documentation is at **https://lesliesrussell.github.io/chezstro/**. It is a
chezstro site in [`docs/`](docs/); run `just docs-dev` to read it locally.

```scheme
;; src/pages/index.ss
(define posts (sort-by 'date (get-collection "blog") string>?))

`(Base (@ (title "Home"))
   (h1 "Hello from Scheme")
   (island (@ (component "Counter") (client "visible") (props ((start . 3)))))
   (ul ,@(map (lambda (p) `(PostCard (@ (post ,p)))) posts)))
```

## Quick start

Install with Homebrew. The formula brings Chez Scheme 10, plus libsodium for
server islands and webp for image optimization:

```sh
brew install lesliesrussell/chezstro/chezstro
```

Or run it from a clone. That needs only Chez Scheme 10 (`brew install
chezscheme`; the binary may be called `chez` or `scheme`; set `CHEZ=` to
override). Link `bin/chezstro` onto your PATH, or run it from the clone as below:

```sh
bin/chezstro new my-site      # asks for a template; --template blog -y to skip
bin/chezstro dev my-site      # http://127.0.0.1:4321, rebuild-on-save + live reload
bin/chezstro build my-site    # -> my-site/dist
bin/chezstro preview my-site  # serve dist/ as-is
bin/chezstro routes my-site   # list routes
bin/chezstro add react sitemap my-site  # edit the config for you (see below)
bin/chezstro check my-site    # undefined names, unknown props, links, anchors, alt text (exit 1 on problems)
bin/chezstro info my-site     # versions, where chezstro lives, the project's settings
bin/chezstro serve my-site    # production server: dist/ + on-demand pages
```

In a terminal, `dev` takes one-letter commands: `o` + enter opens the browser,
`r` rebuilds now, `q` quits, `h` lists them. They work whenever `dev` is the
terminal's foreground job, so `chezstro dev &` followed by `fg` works too;
`--no-hotkeys` turns them off. `dev --open` opens the browser when the
server starts.

A save that changes only CSS swaps the page's styles, and one that changes
only islands remounts them from their new code; either way the page isn't
reloaded. Anything else reloads it.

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

## Creating a project

`chezstro new` asks where the project should go, which template to start
from, and whether to run `git init`. Pass options to skip the questions; with
no terminal attached it uses the defaults.

| Template | What you get |
|---|---|
| `basics` (default) | A welcome page that tours the project: where things live, the commands, next steps with code, links to Scheme docs |
| `blog` | `examples/blog`: collections, tags, pagination, RSS, an island, i18n, view transitions |
| `docs` | Docs from a Markdown collection: sectioned sidebar, "on this page", previous/next |
| `minimal` | One page |
| `ssr` | `(output . server)`: a cookie-backed form, a JSON endpoint, one prerendered page |

```sh
chezstro new my-site --template docs --git -y
chezstro new my-site --template ada/site-template        # GitHub repo (main branch)
chezstro new my-site --template ada/mono/sites/blog#v2   # sub directory at a ref
chezstro new my-site --template gitlab:ada/site          # also bitbucket:, https://, git@, file://
chezstro new my-site --template ../another-site          # any local chezstro project
chezstro new my-site --dry-run                           # list the files, write nothing
```

| Option | |
|---|---|
| `--template <t>` | a built-in name, a directory, or a git repository (cloned with `git clone --depth 1`) |
| `--title <s>` | the `title` in `chezstro.config.ss` (default: from the directory name) |
| `--git` / `--no-git` | `git init` plus a first commit. With `-y` the default is yes, unless the directory is already inside a git repository |
| `-y`, `--yes` | accept every default |
| `--dry-run` | print the plan |
| `--no-ai` | skip `AGENTS.md` |

The copy leaves out `dist/`, caches, `.git`, symbolic links (they are listed,
never followed) and dotfiles other than `.gitignore` and `.dockerignore`.
Remember that a template's pages are Scheme code that runs when you build, so
only use templates you trust. A `a/b` path whose `a/` exists locally is never
fetched from GitHub. It writes a `README.md` (unless the template has one), a
`.gitignore`, and an `AGENTS.md` that explains the project to coding agents.
`--add <name>` (repeatable) runs `chezstro add` on the new project.

### `chezstro add`

`chezstro add <name>... [dir]` edits `chezstro.config.ss` in place. It keeps
your comments and layout, and running it twice changes nothing. It reads the
file with Chez's own reader, so brackets, `#;` and `#| |#` comments are
understood, and it checks that the change took before writing.

| Name | Adds |
|---|---|
| `sitemap` | `"sitemap"` to `integrations` (it needs `site` to be set) |
| `robots`, `analytics` | `"robots"` or `"analytics"` to `integrations` (see [Ready-made integrations](#ready-made-integrations)) |
| `react`, `preact`, `vue`, `svelte`, `solid` | the framework's packages to `import-map`, served from esm.sh, for [framework islands](#framework-islands) |
| `tailwind` | `src/styles/global.css` with `@import "tailwindcss";` (or that line first in an existing one); no config change. See [Stylesheets and Tailwind](#stylesheets-scripts-and-tailwind) |
| `src/integrations/x.ss` | a local integration file to `integrations` |

Import-map entries you have already pointed somewhere else are left alone.

## Project layout

```
chezstro.config.ss     ((site . "https://example.com") (base . "/") (out-dir . "dist") (format . directory))
public/                copied verbatim
src/pages/             file-based routes
src/layouts/           components (loaded before pages)
src/components/        components (loaded before pages)
src/content/           content collections; config.ss holds schemas
src/islands/           client JS for islands
src/assets/            images processed by Image / Picture
src/styles/            stylesheets linked with Stylesheet (Sass, PostCSS, Tailwind)
src/scripts/           scripts linked with Script (TypeScript, npm packages)
src/middleware.ss      (define (on-request next) ...): runs around every page
src/actions.ss         (define-action 'name schema handler): server functions
```

## Concepts, mapped from Astro

| Astro | chezstro |
|---|---|
| `src/pages/about.astro` | `src/pages/about.ss`: forms evaluated top to bottom; the **last value** is the page (SXML) |
| MDX (`.mdx`) | `.mdx` pages and collection entries: `{(Card (@ (title "x")))}` (SXML), `{,(expr)}` (evaluated, `frontmatter` in scope), and `:::(Callout (@ (type "tip")))` ... `:::` containers whose Markdown body becomes the children |
| `about.md` with `layout:` | same: frontmatter `layout: Post` names a component; it receives frontmatter, `headings` and `url` as props |
| `[slug].astro` + `getStaticPaths` | `[slug].ss` + `(define (get-static-paths) (list (static-path '((slug . "a")) '((k . v))) ...))` |
| `[...path].astro` | `[...path].ss` (rest param; `""` maps to the parent route) |
| `paginate()` | `(paginate items page-size [extra-params] [extra-props])` in `get-static-paths` of a `[page]` / `[...page]` route; `(prop 'page)` holds `data`, `current-page`, `last-page`, `url` (`prev`/`next`/`first`/`last`) |
| `Astro.params` / `Astro.props` | `params` / `props` (alists), or `(param 'slug)` / `(prop 'title)` |
| `Astro.url` | `url`, `(current-url)` |
| `rss.xml.js` endpoint | `rss.xml.ss`: return a string, or SXML (rendered as XML) |
| `.astro` components | `(define-component (Card title [href "#"]) ...)` used as `(Card (@ (title "x")) children...)` |
| `<slot />`, `<slot name="x" />` | `(slot)`, `(slot (@ (name "x")) fallback...)`; fill with `(@ (slot "x"))` on a child |
| `<style>` in a component (scoped) | `(style "...")` in a component's template: scoped and moved into `<head>` |
| `import '../styles/global.css'`, Tailwind (`astro add tailwind`), Sass, PostCSS | `(Stylesheet (@ (src "global.css")))` for `src/styles/global.css`, under a hashed name; `chezstro add tailwind`; `.scss`, `postcss.config.mjs` and Tailwind run through Node with the project's packages; see [Stylesheets and Tailwind](#stylesheets-scripts-and-tailwind) |
| `is:global`, `is:inline`, `:global()` | `(style (@ (global)) ...)`, `(style (@ (inline)) ...)`, `:global(sel)` |
| `class:list` | `(class-list "a" (cons active? "on") #f)` |
| `getCollection` / `defineCollection` | `(get-collection "blog" pred)`, `(define-collection blog (title string) (draft boolean #f))` |
| Live collections (`getLiveCollection`, `getLiveEntry`) | `(loader (live-loader collection-proc entry-proc))`; `(get-live-collection 'products filter)`, `(get-live-entry 'products id)` in on-demand pages |
| `entry.render()` | `(render-entry e)`, `(entry-headings e)` |
| `client:load/idle/visible/media/only` | `(island (@ (component "X") (client "visible") (props ,alist)) fallback...)` |
| Shiki code highlighting, `<Code />` | built in at build time: fenced code is highlighted; `(Code (@ (lang "js") (code "...")))` |
| `redirects` config | `(redirects . (("/old" . "/new") ("/posts/[slug]" . "/blog/[slug]/") ("/go" . ((destination . "https://x.dev") (status . 302)))))`: meta-refresh pages in the build, real 3xx responses in `dev`/`preview`; dynamic sources expand from the pages built at the destination |
| `<ClientRouter />`, `transition:name`, `transition:persist` | `(ViewTransitions)` in `<head>` (native cross-document transitions, no JS) or `(ViewTransitions (@ (router #t)))` (client router with prefetch-on-hover); attributes `(transition-name "hero")`, `(transition-persist "player")` |
| `prefetch` config, `data-astro-prefetch`, `prefetch()` from `astro:prefetch` | `(prefetch . #t)` or `((prefetch-all . #t) (default-strategy . "viewport"))`, `(data-prefetch "tap")` on links, `import { prefetch } from '/_chezstro/prefetch.js'`; see [Prefetch](#prefetch) |
| `csp` (`experimental.csp`) | `(csp . #t)`: a policy meta with hashes of each page's inline scripts and styles; see [Content Security Policy](#content-security-policy) |
| Container API (`experimental_AstroContainer`) | `(open-container root)`, `render-component`, `render-page`, `render-page-html`; see [Container API](#container-api) |
| `i18n` routing, `Astro.currentLocale`, `getRelativeLocaleUrl`, fallback | `(i18n . ((locales "en" "fr") (default-locale . "en") (fallback . (("fr" . "en")))))`; pages in `src/pages/fr/`; `(current-locale)`, `(locale-url "fr" [path])`; hreflang alternates in the sitemap |
| Integrations API (`astro:config:setup`, `astro:build:done`, remark/rehype plugins, dev middleware) | `(integrations . ("src/integrations/x.ss" "sitemap"))`; a file evaluates to `(integration "name" 'config f 'build-start f 'transform-markdown f 'transform-html f 'build-done f 'dev-request f)`, and `'dev-toolbar-app` for a dev toolbar app (`addDevToolbarApp`) |
| On-demand rendering (`output: 'server'`, `export const prerender = false`, `Astro.request`, `Astro.cookies`, `Astro.redirect`, API routes) | `(output . server)` or `(define prerender #f)`; `request-query`, `request-header`, `request-cookie`, `request-form`, `set-status!`, `set-header!`, `set-cookie!`, `(redirect url)`, `(response body status headers)`; served by `chezstro dev`, `preview` and `serve` |
| Server islands (`server:defer`) | `(server-island (@ (component "Name") (props alist)) fallback ...)`; props encrypted with libsodium; see [Server islands](#server-islands) |
| Actions (`astro:actions`, `defineAction`, `accept: 'form'`, `Astro.getActionResult`, `ActionError`) | `src/actions.ss` with `(define-action 'name schema handler)`; `(action-url 'name)` for forms, `(action-result 'name)`, `(action-error 'code "msg")`; `_chezstro/actions.js` for scripts; see [Actions](#actions) |
| Sessions (`Astro.session`, session drivers) | `(session-get 'k)`, `(session-set! 'k v)`, `(session-regenerate!)`, `(session-destroy!)`; `(session . ((driver . memory\|fs)))`; see [Sessions](#sessions) |
| Middleware (`src/middleware.ts`, `onRequest`, `sequence`, `context.locals`, `next(rewrite)`) | `src/middleware.ss` with `(define (on-request next) ...)`; `(sequence a b)`, `(local-set! 'k v)` / `(local-ref 'k)`, `(next "/path")`; see [Middleware](#middleware) |
| Islands in Scheme (no Astro equivalent) | `src/islands/Counter.ss` with `(render props)` and `(mount root props)`, `(island (@ (component "Counter") (framework "scheme") (client "visible")))`: rendered on the server in Chez, hydrated in the browser by chez-wasm (Chez Scheme in WebAssembly); see [Scheme islands](#scheme-islands) |
| `@astrojs/react` / `preact` / `vue` / `svelte` / `solid-js` (server-rendered, hydrated; `.svelte` files and Solid JSX compiled in Node) | `(island (@ (component "Chart") (framework "react") (client "visible")))`, Node and the npm packages for the server render, and `(import-map . (("react" . "https://esm.sh/react@19") ...))` for the browser; see [framework islands](#framework-islands) |
| TypeScript and JSX components (`Chart.tsx`) | `src/islands/Chart.tsx` (or `.ts`, `.jsx`), compiled with esbuild in Node; local imports bundled, npm packages through the import map; see [TypeScript and JSX](#framework-islands) |
| `<script>` in a component (bundled, TypeScript, npm imports) | `(Script (@ (src "main.ts")))` for `src/scripts/main.ts`: bundled with esbuild, npm packages included, under a hashed name; see [Scripts](#stylesheets-scripts-and-tailwind) |
| `@astrojs/sitemap` | built in: `sitemap.xml` is written when `site` is set |
| `@astrojs/rss` | `(rss-feed '((title . ...) (description . ...) (items . ...)))` in an endpoint |
| `astro-robots-txt`, analytics integrations (`@astrojs/partytown` aside) | `"robots"` and `"analytics"` (Plausible, Google, Umami, Fathom) in `integrations` |
| `<Image />`, `<Picture />` (`astro:assets`) | `(Image (@ (src "hero.jpg") (alt "...") (width 800) (widths (400 800))))`, `(Picture ...)`, plus `image-url` and `image-size` |

### Pages

SXML is `(tag (@ (attr value) ...) child ...)`. Strings are escaped; use
`(raw "<b>html</b>")` to insert HTML verbatim. An `html` root element gets a
doctype. Attribute values may be strings, numbers, `#t` (bare attribute), `#f`
(omitted) or lists (joined with spaces). Any element whose tag names a
registered component is replaced by the component's output, so components
compose like markup.

### Islands

```scheme
`(island (@ (component "Counter") (client "visible") (props ((start . 3)))))
```

renders `<chez-island component="Counter" client="visible" props='{"start":3}'>`.
If a Scheme component called `Counter` exists, it is server-rendered inside the
island (SSR plus hydration). `src/islands/Counter.js` exports
`default function (element, props)`. The ~1 KB island runtime is linked only on
pages that contain an island. `client` is one of `load`, `idle`, `visible`,
`media` (with `(media "(max-width: 600px)")`) or `only` (no server render).

### Framework islands

You can use React, Preact, Vue, Svelte or Solid components as islands, and
they work as in Astro: React, Preact and Vue components render to HTML on
the server, at build time or per request, and then hydrate in the browser
according to their `client` directive.

| Astro | chezstro |
|---|---|
| `<Chart client:visible />` (`load`, `idle`, `media` too) | `(island (@ (component "Chart") (framework "react") (client "visible")))`: rendered on the server, hydrated when visible |
| `<Chart />` | no `client`: rendered on the server as static HTML, no JavaScript |
| `<Chart client:only="react" />` | `(client "only")`: rendered in the browser only |

Rendering on the server needs [Node.js](https://nodejs.org) and the
framework's packages installed in the project, as Astro does:

```sh
npm install react react-dom                 # React
npm install preact preact-render-to-string  # Preact
npm install vue                             # Vue
```

The browser gets the same packages through the import map (`chezstro add
react` writes it):

```scheme
;; chezstro.config.ss: where the browser gets each package
(import-map . (("react" . "https://esm.sh/react@19")
               ("react-dom/client" . "https://esm.sh/react-dom@19/client")))
```

```scheme
(island (@ (component "Chart") (framework "react") (client "visible")
           (props ((points . #(1 4 9))))))
```

`src/islands/Chart.js` default-exports the component. On the server its
imports (`react` and so on) resolve from `node_modules`, in the browser
through the import map, so keep the versions the same. Plain JS works as
is, e.g. `htm` or `h()` calls. An island written as `Chart.tsx` (or `.ts`,
`.jsx`) is compiled with esbuild (`npm install esbuild`) in the same Node
process. Its own imports are bundled in. `/_chezstro/actions.js`, `env.js`
and `prefetch.js` stay imports, and work while the island renders on the
server too. npm packages stay on the import map, which then needs
`react/jsx-runtime` (`chezstro add react` adds it).
JSX is React's unless the import map has only Preact, or
`(jsx-import-source . "preact")` or a `tsconfig.json` says otherwise. Types
aren't checked. `.svelte` files and `.jsx`/`.tsx` islands that import
`solid-js` are compiled with Svelte's and Solid's compilers, for the browser
and for the server (`npm install svelte esbuild`, or `solid-js
babel-preset-solid @babel/core@7 esbuild`), and render on the server like
React's. `.vue` files need Vue's tooling: build them into an ES module in
`src/islands/`.

- One `node` process renders every island of a build; set `CHEZSTRO_NODE`
  if `node` isn't on your `PATH`. Builds use `NODE_ENV=production`,
  `chezstro dev` uses `development`. What components log goes to
  `.chezstro-cache/ssr/node.log`.
- A component that throws fails the build (or shows the dev error page),
  naming the island.
- A precompiled `.js` Svelte or Solid island can't render on the server:
  give it `(client "only")`.
- `(client "only")` islands don't need Node to render (a `.svelte`, `.ts`
  or `.tsx` one is still compiled in Node); their children show
  until the component mounts. A server-rendered island doesn't use its
  children: its HTML is the component's.
- Renders run one at a time, so a component that waits on something slow
  (a fetch at render time) holds up the others; one that never finishes
  holds up the build.
- Pages rendered per request render their islands every time; prerendered
  ones reuse a render with the same props within a build.
- A standalone server (`(adapter . standalone)`) rendering on-demand pages
  with framework islands needs Node and the packages where it runs:
  prerendered pages already hold their HTML.

Pages with islands get the import map as the first element of `<head>`. The
adapters are `/_chezstro/frameworks/{react,preact,vue,svelte,solid}.js`; for
server-rendered islands they hydrate (`hydrateRoot`, Preact's `hydrate`,
`createSSRApp`, Svelte's and Solid's `hydrate`) instead of mounting. `props` arrive as the component's
props.

### Scheme islands

An island can be Scheme: `src/islands/Counter.ss` defines `(render props)`,
which returns SXML, and `(mount root props)`, which runs in the browser.
The server renders it with Chez, and the browser runs the same file with
chez-wasm, Chez Scheme compiled to WebAssembly,
booted once per page and shared by its Scheme islands.

```scheme
(define (render props) `(button (@ (type "button")) ,(prop props 'start 0)))
(define (mount root props)
  (let ([n (prop props 'start 0)] [b (dom-query root "button")])
    (dom-on b "click" (lambda (e) (set! n (+ n 1)) (dom-text! b (number->string n))))))
```

```scheme
(island (@ (component "Counter") (framework "scheme") (client "visible") (props ((start . 5)))))
```

- Props are Scheme data, written into the page and read back, so symbols
  and exact numbers survive. `(prop props 'key [default])` reads one.
- With no `client` the island is HTML only and needs nothing in the
  browser. `(client "only")` renders it in the browser.
- In the browser: `dom-query`, `dom-query-all`, `dom-text!`, `dom-value`,
  `dom-attr!`, `dom-on` (removed when the island unmounts), `dom-render!`
  (SXML, escaped as on the server), `sxml->html`, and chez-wasm's `js-*`.
- The build compiles each island with chez-wasm's compiler (cached in
  `.chezstro-cache/scheme-islands/`). It finds chez-wasm at
  `CHEZSTRO_CHEZ_WASM` (a folder with `bin/chez-wasm` and
  `share/chez-wasm/`) or on the `PATH`; `chezstro info` shows it.
- With `(csp . #t)`, pages that hydrate one allow `'wasm-unsafe-eval'`.

### Deploying

`chezstro build` writes plain files, so `dist/` can go to any static host.
To write a host's configuration as well, name it in the config:

```scheme
(deploy . netlify)              ; or cloudflare, vercel, or a list: (netlify vercel)
```

| Target | Files in `dist/` |
|---|---|
| `netlify` | `_redirects` (rules end in `!`, so they win over the meta-refresh pages), `_headers` |
| `cloudflare` | `_redirects`, `_headers` (Cloudflare Pages) |
| `vercel` | `vercel.json`: `redirects`, `headers`, and `trailingSlash` (or `cleanUrls` with `(format . file)`) |

Redirects come from the `redirects` config. `[param]` becomes `:param`, and
`[...rest]` becomes `*`/`:splat` (or `:rest*` on Vercel). They are prefixed
with `base`, and each source is listed with and without a trailing slash.
Every target marks `_assets/*` immutable. A `_redirects` or `_headers` of
your own in `public/` is kept, and your rules go first. A `public/vercel.json`
is an error, because chezstro writes its own. On-demand pages need
`chezstro serve`, so a build that has them fails with `deploy` set.

#### A standalone server

`(adapter . standalone)` makes `chezstro build` also write `dist/_server/`.
It holds the chezstro libraries, your config and `src/`, and a launcher, so
`dist/` runs on its own anywhere Chez Scheme 10 is installed. You don't need a
chezstro checkout or the project directory:

```sh
chezstro build
scp -r dist server:/srv/app
ssh server 'HOST=0.0.0.0 PORT=8080 sh /srv/app/_server/run'   # or --host / --port
```

It serves `dist/` with the production caching described under on-demand
rendering, and renders on-demand pages from the bundled sources. No server
ever serves `/_server/`. The `ssr` template turns the adapter on and ships a
`Dockerfile` (Debian trixie's `chezscheme` package) and a `.dockerignore`, so
`chezstro build && docker build -t app . && docker run -p 8080:8080 app` is the
whole deploy. `HOST` only counts when it is an IP address.

### On-demand rendering (SSR)

Pages are prerendered by default. To render a page or endpoint for every
request, put `(define prerender #f)` in it. To make that the default, set
`(output . server)`, then opt individual pages back into prerendering with
`(define prerender #t)`. The value can be any expression, e.g.
`(define prerender (not (config-ref 'preview-mode #f)))`. It's evaluated at
build time and must be `#t` or `#f`. On-demand routes can be dynamic (`[id].ss`) without
`get-static-paths`; `param` reads the URL.

```scheme
;; src/pages/api/[id].json.ss  — answers any method
(define prerender #f)
(response (json->string `((id . ,(param 'id)) (method . ,(request-method))))
          200 '(("Content-Type" . "application/json")))
```

```scheme
;; src/pages/subscribe.ss
(define prerender #f)
(if (string=? (request-method) "POST")
    (let ([email (request-form "email")])
      (set-cookie! "subscribed" "1" '((max-age . 31536000) (http-only . #t)))
      (redirect (string-append "/thanks/?email=" (url-encode email)) 303))
    `(Base (@ (title "Subscribe")) (form (@ (method "post")) (input (@ (name "email"))))))
```

| reading the request | shaping the response |
|---|---|
| `(request-method)`, `(request-path)`, `(request-url)` | `(set-status! 404)` |
| `(request-query)` / `(request-query "q")` | `(set-header! "Cache-Control" "max-age=60")` |
| `(request-header "accept")` | `(set-cookie! name value '((max-age . n) (path . "/") (http-only . #t) (secure . #t) (same-site . "Lax")))` |
| `(request-cookie "session")` | return `(redirect "/login")` or `(redirect url 301)` |
| `(request-form "name")` (urlencoded), `(request-body)` | return `(response body status headers)` for full control |
| `(on-demand?)` | `(url-encode s)` |

`chezstro build` writes the prerendered pages and lists the on-demand routes
(`λ`). `chezstro serve` (the same as `preview`) serves `dist/` and renders
on-demand routes from `src/`, so deploy the whole project, or set
`(adapter . standalone)` to make `dist/` self-contained (see
[Deploying](#deploying)). Static files and
redirects win over on-demand routes. Request bodies are limited to 1 MiB
(change it with `(max-body . "10M")`, or a byte count) and must have a
Content-Length; chunked uploads get a 411. A body may take 2 s plus
1 s per 64 KiB to arrive, after which the server answers 408.
Header values can't contain CR or LF. The server handles up to 64
connections at once, each on its own thread, and serves static files and
renders on-demand pages in parallel. Connections stay open for more
requests (HTTP/1.1 keep-alive, including pipelined requests) until 5 s pass
idle, 100 requests have been served, or the server is near its connection
limit. Text responses of 1 KiB or more (HTML, CSS, JavaScript, JSON, SVG,
XML) are sent gzipped to clients that accept it, using the system zlib
when there is one; static files are compressed once and cached. A
response that sets its own `Content-Encoding` or
`Cache-Control: no-transform` is left as it is. Send that header from
a page that shows a secret (a token, say) next to text taken from the
request: compressing both together can leak the secret a byte at a time
(the BREACH attack). A gzipped response's ETag is weak (`W/"..."`), so a
page that answers `If-None-Match` itself should compare ETags without
the `W/`. Static files of more than 8 MiB are sent uncompressed. Each request's state (request, locals,
session, components a page defines) belongs to its thread, but your own
top-level variables in `src/` are shared, so guard any you change with a
mutex. Each page is compiled once and then called per request. A page
that `set!`s a variable from `src/`, or defines a name that already
exists (`url`, `params`, a component), runs the slower way instead: in a
fresh copy of the project's environment each time, as on the top level.
Output from `display` or `printf` in pages can interleave between
requests; chezstro's own log lines don't. `dev` renders one request at a time, since it rebuilds in whichever
request notices a change. For production, run it behind a reverse proxy. `chezstro check` treats links to
on-demand routes as valid.

Caching under `preview` and `serve`: the images chezstro writes to `_assets/`
have hashed names (`photo.3knroetu.800w.avif`) and are sent with
`Cache-Control: public, max-age=31536000, immutable`. `_assets/` belongs to
chezstro, so a build with a `public/_assets/` folder fails. Other
files get `public, max-age=0, must-revalidate` with an `ETag` and
`Last-Modified`, so a revalidation costs a `304`. On-demand responses are
`no-store` unless the page calls `(set-header! "Cache-Control" ...)`. `dev`
never caches.

### Middleware

`src/middleware.ss` defines `on-request`, a procedure of one argument,
`next`. It runs around every page and endpoint: per request for pages
rendered on demand, and once per page at build time for prerendered ones.
`(next)` renders the page and returns its response; `on-request` returns
that response, a changed copy, or its own `(response ...)` or
`(redirect ...)`.

```scheme
;; src/middleware.ss
(define (auth next)
  (local-set! 'user (and (on-demand?) (request-cookie "user")))
  (if (and (on-demand?) (string-prefix? "/admin" (request-path)) (not (local-ref 'user)))
      (redirect "/login/")              ; short-circuit: the page never renders
      (next)))

(define (headers next)
  (response-with-header (next) "X-Frame-Options" "DENY"))

(define on-request (sequence headers auth))   ; outermost first
```

| In middleware | |
|---|---|
| `(next)` | render the page, returning its response, with the headers and cookies the page set |
| `(next (href "/other/"))` | render another route instead (a rewrite), keeping the browser's URL. The target includes `base`, like `redirect`, and keeps the query string unless it has its own. It renders fresh: nothing the first render set carries over. A built file, or the 404 page if nothing matches |
| `(local-set! 'key v)` | pass a value to the page, its layout and components, which read it with `(local-ref 'key [default])`; `(locals)` lists them |
| `(sequence mw ...)` | chain middleware; a rewrite in one still runs the rest |
| `(response-status r)` `(response-body r)` `(response-headers r)` | read a response |
| `(response-with-header r name value)` | a copy with a header set (`Set-Cookie` adds one) |
| `(stream-response (lambda (send) ...) [status] [headers])` | a page or endpoint that sends its body in pieces as they're made (chunked); on demand only |

Everything a page can use works in middleware too: `request-*`,
`set-cookie!`, `set-header!`, `(current-url)`, `(on-demand?)`. At build time
there is no request, so check `(on-demand?)` before reading one or setting
headers. A prerendered page must come out with status 200 and can't be
rewritten, and the headers on its response are dropped (a static file has
none); `(define prerender #f)` makes it answer per request. `set-status!` and
`set-header!` in middleware before `(next)` set defaults the page can
change (a `Cache-Control` the page sets wins); after `(next)` they win. Static files served
by `dev`, `preview` and `serve` don't pass through middleware.

### Server islands

`(server-island (@ (component "Avatar") (props ((size . 48)))) fallback ...)`
leaves a component out of a built page and fetches it from
`<base>_server-islands/Avatar` when the page loads, rendered per request
with cookies, the session and the middleware. Props travel encrypted
(libsodium's XChaCha20-Poly1305; `brew install libsodium`), with a key in
`.chezstro-cache/islands.key` or `CHEZSTRO_ISLANDS_KEY`. Islands need a
server (`dev`, `preview`, `serve` or a standalone build).

### Actions

Actions are server functions with checked input, callable from a form or
from a script. Define them in `src/actions.ss`:

```scheme
(define-action 'subscribe
  '((email string (min . 3))                 ; (name type option ...)
    (count integer optional (default . 1))
    (plan (one-of "free" "pro"))
    (agree boolean))
  (lambda (input)                            ; an alist, already checked
    (unless (session-get 'user) (action-error 'unauthorized "log in first"))
    `((subscribed . ,(alist-ref input 'email)))))
```

Types are `string`, `number`, `integer`, `boolean`, `any` and
`(one-of v ...)`; options are `optional`, `(default . v)`, and `(min . n)` /
`(max . n)` (a length for strings). Form values are text, so they are
converted: `"3"` for an `integer` (numbers use JSON's decimal syntax, at
most 400 characters, nothing infinite or NaN), a checkbox for a `boolean`
(unticked means `#f`), and an empty field counts as missing. A schema of `#f` passes the
input through as it came.

From a form, post to the page itself; the action runs first, then the page
renders and reads the result:

```scheme
(let ([r (action-result 'subscribe)])        ; #f unless this request ran it
  `(form (@ (method "post") (action ,(action-url 'subscribe)))   ; "?_action=subscribe"
     (input (@ (name "email")))
     ,(if (and r (alist-ref r 'error)) `(p "Check your email address") "")
     (button "Subscribe")))
```

From a script, `POST <base>_actions/subscribe` with a JSON object or a form
body, or use the generated helper:

```js
import { actions } from "/_chezstro/actions.js";
const { data, error } = await actions.subscribe({ email: "ada@example.com", agree: true });
// error: { code: "bad-request", message: "invalid input", fields: { email: "required" } }
```

A result is `((data . value))` or `((error . ((code . "...") (message .
"...") (fields . ((email . "required"))))))`; over HTTP it's the same as
JSON, with the error's status. `(action-error code message)` stops an
action with one of `bad-request` 400, `unauthorized` 401, `forbidden` 403,
`not-found` 404, `method-not-allowed` 405, `conflict` 409,
`payload-too-large` 413, `unprocessable-content` 422, `too-many-requests`
429 or `internal-server-error` 500. Any other error is a 500 whose message
shows only in `dev`. An action returns data to write as JSON, not a
`response` or `redirect`. Actions run inside the middleware and can use
sessions, cookies and locals. A POST whose `Origin` isn't the site's own
host, or whose `Sec-Fetch-Site` is `cross-site`, is refused with a 403
(CSRF protection). The site's own hosts are the `Host` header,
`X-Forwarded-Host` (for a proxy that rewrites `Host`), and the host of
`(site . "https://...")` in the config. A page that also handles its own POSTs should leave
those with `?_action=` alone.

### Sessions

Pages rendered on demand can keep data on the server between requests. The
browser holds only a random 256-bit id in an http-only `SameSite=Lax`
cookie. A session is loaded the first time a page uses it and saved, with
its cookie, only when it changed, so visitors who never get one set no
cookie.

```scheme
(session-set! 'cart (cons (param 'id) (session-get 'cart '())))
```

| | |
|---|---|
| `(session-get 'key [default])` | read a value |
| `(session-set! 'key value)` / `(session-delete! 'key)` | change it |
| `(session-keys)`, `(session-id)` | what's stored; the id, or `#f` before the first save |
| `(session-regenerate!)` | a new id for the same data: do it on login, so a planted id is useless |
| `(session-destroy!)` | delete the session and clear the cookie |

```scheme
(session . ((driver . memory)        ; default; forgotten on restart. fs: one file per session
            (dir . ".sessions")      ; fs only; relative to the project
            (ttl . 86400)            ; seconds; renewed once half has passed
            (cookie . "chezstro_session")
            (secure . #f)))          ; #t behind HTTPS
```

The `fs` driver writes values with `write`, so they must read back `equal?`
(no procedures or records). A standalone bundle's project directory is
replaced on every build, so give `fs` an absolute `dir` in production.
Sessions work in middleware too, which is the place for a login check;
middleware also runs for prerendered pages at build time, where there is no
session, so guard it with `(on-demand?)`. A session expires `ttl` seconds
after it was last saved, and is saved again when a request finds it more
than half expired. The `fs` store is a private (0700) directory when chezstro creates it (one
you make yourself should be 0700 too: the file names are the ids), and a
failed write or delete is a 500, so a logout never quietly fails. The
memory driver hands back stored values themselves: change a list or vector
you read only through `session-set!`.

### Environment variables

Declare what a site needs, and chezstro checks it at build and server start:

```scheme
(env . ((API_URL string client public)        ; also in /_chezstro/env.js
        (API_KEY string)                      ; server-only text is secret by default
        (PORT integer (default . 8080))
        (DEBUG boolean optional)))
```

Values come from the process environment, then `.env`. Read them with
`(env-get 'API_KEY)`. A build fails if a secret's value ends up in a built
file. Types are `string`, `number`, `integer`, `boolean` and `(one-of ...)`.

### Integrations

```scheme
;; src/integrations/external-links.ss
(integration "external-links"
  'transform-markdown
  (lambda (nodes) (map mark-external-links nodes)))
```

```scheme
;; chezstro.config.ss
(integrations . ("src/integrations/external-links.ss" "sitemap"))
```

Each entry is either a file, evaluated in the page environment and ending in
an `integration` value, or the name of a built-in. Hooks run in list order:

| hook | called with | returns |
|---|---|---|
| `config` | the config alist | the new config alist |
| `build-start` | out-dir | — |
| `transform-markdown` | the SXML nodes of every Markdown render | nodes |
| `transform-html` | each `.html` page and its URL | html string |
| `build-done` | out-dir, `(url . file)` pages | — |
| `dev-request` | method and raw path (`chezstro dev` only) | `#f` or `(status content-type body)` |

A `config` hook may also change `integrations` or `sitemap`: the list is
loaded again, and integrations it adds get their own `config` hook. The
sitemap is the built-in `"sitemap"` integration. It's added automatically
unless you list it yourself or set `(sitemap . #f)`. An error inside a hook is
reported with the integration's name. Keep integration files under `src/` so
`chezstro dev` reloads them. `dev-request` gets no request body.

### Ready-made integrations

Besides `"sitemap"`, list these by name in `integrations`
(`chezstro add robots analytics` does it for you).

#### robots

`"robots"` writes `robots.txt`, unless `public/` has one. With no settings
every crawler may read everything, and with `site` set (and the sitemap on)
it points at `sitemap.xml`:

```scheme
(robots . ((policies . (((user-agent . "*") (allow . "/") (disallow . ("/admin/" "/drafts/")))
                        ((user-agent . "GPTBot") (disallow . "/") (crawl-delay . 10))))
           (sitemap . #t)))
```

Each policy takes `user-agent`, `allow` and `disallow` (a path or a list),
and `crawl-delay` in seconds. Crawlers read `robots.txt` at the root of a
domain only: with a `base`, publish the file there yourself.

#### analytics

`"analytics"` adds a provider's script to the `<head>` of every built page
(not in `chezstro dev`, nor in an on-demand page that returns a response of
its own):

```scheme
(analytics . ((plausible . "example.com")))   ; "a.com,b.com" for several
(analytics . ((plausible . ((domain . "example.com") (src . "https://stats.example.com/js/script.js")))))
(analytics . ((google . "G-XXXXXXX")))
(analytics . ((umami . ((website-id . "94db1cb1-...") (src . "https://cloud.umami.is/script.js")))))
(analytics . ((fathom . "ABCDEFG")))
```

No script is inline (Google's setup is `/_chezstro/gtag.js`), so under a
[Content Security Policy](#content-security-policy) add the provider's
site to `script-resources`, keeping `'self'` (it replaces the default:
`("'self'" "https://plausible.io")`), and its collector to a `connect-src`
directive.

#### RSS

`rss-feed`, for an endpoint, makes an RSS 2.0 feed as `@astrojs/rss` does.
It needs `site`. A link is a path from the site's root, made absolute with
`site` and `base` (so leave `base` out of it, unlike Astro), or a full URL.
With `(format . file)`, link to `/blog/a.html`.

```scheme title="src/pages/rss.xml.ss"
(rss-feed
  `((title . "My blog")
    (description . "Notes and news")
    (items . ,(map (lambda (p)
                     `((title . ,(entry-ref p 'title))
                       (link . ,(string-append "/blog/" (entry-slug p) "/"))
                       (pub-date . ,(entry-ref p 'date))
                       (description . ,(entry-ref p 'description))))
                   (get-collection "blog")))))
```

The feed takes `title`, `description`, `link` (`/` by default), `language`,
`items` and `custom-data` (SXML for the channel). An item takes `title` or
`description`, `link`, and optionally `pub-date` (`"YYYY-MM-DD"`, or with a
time and zone, `"2026-03-07T10:30:00+02:00"`; anything else is an error), `content`
(an HTML string or SXML, as `content:encoded`), `categories` and `author`.

### Dev toolbar apps

An integration can add an app to the dev toolbar of `chezstro dev`:
a button, and a panel its module draws in.

```scheme
(integration "tokens"
  'dev-toolbar-app '((id . "tokens") (name . "Design tokens")
                     (icon . "<svg viewBox='0 0 16 16'>...</svg>")
                     (entry . "src/toolbar/tokens.js"))
  'dev-request (lambda (method path)
                 (and (string=? path "/__tokens")
                      (list 200 "application/json" "{\"count\": 42}"))))
```

```js
// src/toolbar/tokens.js
export default {
  async init(canvas, app) {
    const { count } = await (await fetch('/__tokens')).json();
    canvas.innerHTML = `<h2>Design tokens</h2><p>${count} in use</p>`;
    app.onToggled(({ state }) => { /* the panel opened or closed */ });
    app.toggleNotification({ state: true, level: 'warning' });
  },
};
```

- `id` (lowercase letters, digits and `-`), `name` and `entry` (a `.js`
  or `.mjs` file in a folder of the project such as `src/toolbar/app.js`,
  not `src/` itself) are needed; `icon` is SVG markup or a short text, and the
  name shows when there's none. Give `'dev-toolbar-app` more than once for
  more apps.
- The toolbar imports the entry when it starts, and calls `init(canvas,
  app)`. `canvas` is the app's panel, inside the toolbar's shadow root, so
  the page's CSS doesn't reach it, and of the toolbar's only the panel's
  box, colours and font do. The entry can import
  files from its own folder and below: the dev server serves that folder's
  scripts, styles, JSON, images and fonts (no dotfiles, no symbolic links),
  so keep the app in a folder of its own. Apps start side by side; one that
  never finishes `init` holds up no other.
- `app` has `id`, `name`, `onToggled(callback)` (called with `{state}` when
  the panel opens or closes), `toggleState({state})` to open or close it, and
  `toggleNotification({state, level})`, a dot on its button (`level`:
  `info`, `warning` or `error`).
- To talk to the server, answer a `dev-request` hook and `fetch` it.
- The client router keeps the toolbar across pages: listen for
  `chezstro:page-load` on `document` to see a new page.
- An app that throws in `init` shows the error in its panel and the console.

### Internationalization

```scheme
;; chezstro.config.ss
(i18n . ((locales "en" "fr" "pt-br")
         (default-locale . "en")
         (prefix-default-locale . #f)      ; #t: English under /en/, / redirects there
         (fallback . (("fr" . "en")))))    ; missing /fr/... pages redirect to English
```

Put translated pages under `src/pages/<locale>/`; the default locale lives at
the root. With a `fallback`, a page the locale doesn't have redirects to the
fallback locale's: the build writes the redirects for prerendered pages, and
the server (`dev`, `preview`, `serve` and the standalone server) sends a GET
for `/fr/live/` to an on-demand `/live/` (302, keeping the query string).
Only pages fall back, not endpoints, and one step only: with `fr` falling back
to `es` and `es` to `en`, a page only English has is missing in French. In
pages, layouts and components:

- `(current-locale)` is the locale of the page being rendered, e.g. for
  `(html (@ (lang ,(current-locale))))`.
- `(locale-url "fr" "/about/")` gives `/fr/about/`, including `base`.
  `(locale-url "fr")` gives the current page in French, for language switchers.
- `(i18n-locales)`, `(i18n-default-locale)` and `(strip-locale url)` are also
  available.

`sitemap.xml` lists every translation of a page as
`<xhtml:link rel="alternate" hreflang=...>`. To localize collections, use
locale folders such as `src/content/blog/fr/` and filter on `entry-id`.

### Drafts

An entry whose frontmatter has `draft: true` is left out of `get-collection`
(and `get-entry`) in `chezstro build` and `preview`, and kept in `chezstro dev`.
Set `(drafts . #t)` in `chezstro.config.ss` to always include drafts, or
`(drafts . #f)` to hide them in dev as well. `(entry-draft? e)` tells you
whether an entry is a draft.

### Markdown

CommonMark-style:
- **Headings:** ATX (`#`) and setext (underlined with `===` / `---`). Headings
  get unique ids, and layouts receive them as `headings`.
- **Links:** inline links, and reference links (`[text][ref]`, `[ref][]`,
  `[ref]`, with `[ref]: /url "title"` definitions anywhere in the document).
- **Blocks:** lists (loose and tight), blockquotes, GFM tables, raw HTML
  blocks, and fenced code with syntax highlighting.

### Components in Markdown (`.mdx`)

```md
Published {,(format-date (alist-ref frontmatter 'date))}.

{(island (@ (component "Counter") (client "visible")))}

:::(Callout (@ (type "tip")))
Containers hold **Markdown**; close them with `:::`.
:::
```

`.mdx` files (pages in `src/pages/` or collection entries) can embed:
- **`{(...)}`:** literal SXML. Components and islands expand as usual.
- **`{,(...)}`:** a Scheme expression evaluated at build time in the project
  environment, with `frontmatter` bound. Strings become text and lists become
  SXML.
- **Containers:** an element opened with `:::(...)`. Everything up to the
  matching `:::` is parsed as Markdown and becomes its children; containers
  nest.

An expression that fills its whole line is a block; anywhere else it's inline.
`\{` gives a literal brace, and braces inside code are never touched. Plain
`.md` files treat braces as text.

### Scoped CSS

```scheme
(define-component (Card title)
  `(article (h2 ,title) (slot)
     (style "h2 { color: tomato }  :global(.dark) h2 { color: salmon }")))
```

A `(style ...)` element in a component's template is removed from the
template. Its CSS is scoped to that component and added, once per page, to a
single `<style>` in `<head>`. Each element in the template, including slot
content written there, gets a `data-cs-<id>` attribute. Each selector gets
`:where([data-cs-<id>])`, so specificity doesn't change, and bare rules such as
`a { }` can't leak into other components. `@media`, `@supports`,
`@container` and `@layer` blocks are scoped; `@keyframes` and `@font-face` are
not. Pages only carry CSS for the components they render. Styles written
directly in a page aren't touched.

### Stylesheets, scripts and Tailwind

```scheme
(head (Stylesheet (@ (src "global.css"))))   ; src/styles/global.css
```

`Stylesheet` links a sheet from `src/styles/` under a content-hashed name in
`_assets/css/`. Plain CSS is only minified. A `.scss` or `.sass` file, a
`postcss.config.mjs` in the project, or `@import "tailwindcss"` run the sheet
through Node with the project's own packages (`sass`, `postcss`,
`tailwindcss @tailwindcss/postcss`), as Astro does through Vite.
`chezstro add tailwind` writes `src/styles/global.css` for Tailwind 4, which
finds the classes in `.ss` files itself. Every sheet but `_partials` is
processed in each build, so pages rendered per request link the same files
without Node. In `dev`, a stylesheet edit updates styles without a reload.

`(Script (@ (src "main.ts")))` links `src/scripts/main.ts` as a module script
in `_assets/js/`. TypeScript, JSX, or JavaScript that imports anything is
bundled with esbuild (`npm install esbuild`), npm packages included, as Astro
bundles a component's `<script>`. JavaScript with no imports is only
minified. Every file in `src/scripts/` but `_partials` is built, so keep
import-only modules elsewhere (`src/lib/`).

Builds (not `dev`) minify: stylesheets and scoped styles lose whitespace and
comments (`/*! notices */` stay), compiled islands and bundled scripts go
through esbuild's minifier, and plain JavaScript does too when the project
has esbuild installed. `(minify . #f)` keeps everything as written.

### Images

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

### Content Security Policy

`(csp . #t)` starts every built page's `<head>` with a
`<meta http-equiv="content-security-policy">`: `script-src` and `style-src`
allow `'self'`, the import map's sites and, by SHA-256 hash, that page's
inline scripts and styles. `directives`, `script-resources`,
`style-resources`, `script-hashes` and `style-hashes` adjust it. `style`
attributes and `onclick`-style handlers are blocked, the client router
loads pages normally under a policy, and `chezstro dev` sends no policy.

### Container API

Render your components and pages outside a build: in tests, or from
another server. `(chezstro container)` opens a project and renders from it,
the way `chezstro build` and `serve` would.

```scheme
(import (chezscheme) (chezstro container))

(define c (open-container "path/to/site"))

;; a component, with props and children -> an HTML string
(render-component c 'Card '((title . "Hello")) '((p "Some text")))

;; a page -> its HTML, the same as the build writes
(render-page-html c "/blog/hello/")

;; a page or endpoint -> a response, with its status and headers
(define r (render-page c (container-request "/api/hi/?name=Ada" '(("Accept" . "application/json")))))
(response-status r)    ; 200
(response-headers r)   ; (("Content-Type" . "application/json") ...)
(response-body r)
```

Run it with `chez --libdirs <chezstro>/lib --script test.ss`.

- **`(open-container root)`**, or `(open-container root #t)` to render as
  `chezstro dev` would. It reads the config, components, layouts,
  collections and middleware once; then render as often as you like, from
  any thread. Processed images go to `.chezstro-cache/container/`, never
  into `dist/`; a server island's key is the build's
  (`.chezstro-cache/islands.key`).
- **`(render-component c name [props children request])`**: `name` is a
  component's symbol, `props` an alist, `children` a list of SXML nodes.
  The styles the component noted come first in a `<style>`, and the islands
  script when it has islands. `request` is a URL path or a request, for
  components that read it. If the middleware answers instead (a 403), it's
  an error.
- **`(render-page c request)`**: a page (`.ss`, Markdown, `.html`) or
  endpoint, routes tried in the server's order. A prerendered page renders
  as the build writes it (no request, through the middleware and
  `transform-html`), for the paths its `get-static-paths` gives; an
  on-demand one renders for the request, middleware rewrites included (to a
  prerendered page, rendered afresh). As on the server, a prerendered page
  wins over an on-demand route for the same path. The build's own URLs work
  too (`/404.html`), and a path without its `/` or `.html`. Paths don't include `base`. Redirects, actions'
  `/_actions/` endpoint and `public/` files are the server's, not pages:
  they aren't here. A streamed response's body is a stream; `render-page-html`
  refuses it.
- **`(render-page-html c request)`**: the body of a page that answers 200;
  any other status is an error.
- **`(container-request path [headers method body])`**: a request, `GET`
  without headers by default.

### Prefetch

```scheme
((prefetch . #t))                                   ; chezstro.config.ss
(a (@ (href "/about/") (data-prefetch "")) "About")  ; fetched on hover
```

With `prefetch` on, links marked `data-prefetch` load their page early:
`"hover"` (the default, 80 ms or focus), `"tap"`, `"viewport"` or `"load"`.
`((prefetch-all . #t) (default-strategy . "viewport"))` does every same-site
link, and `(data-prefetch "false")` opts one out. Scripts can
`import { prefetch } from '/_chezstro/prefetch.js'`. Pages are fetched once
into the HTTP cache with `<link rel="prefetch">`, never on slow connections
or with data saver on, and pages with the client router prefetch through it
instead.

### View transitions

```scheme
(head ... (ViewTransitions (@ (router #t))))
...
`(h1 (@ (transition-name ,(string-append "title-" slug))) ,title)
```

`(ViewTransitions)` adds `@view-transition { navigation: auto }` (turned off
when the user prefers reduced motion). Browsers that support cross-document
view transitions then animate between pages, with no JavaScript.

`(router #t)` also links the ~3 KB `/_chezstro/router.js`:
- **Navigation:** same-origin link clicks fetch the next page and swap it in
  inside `document.startViewTransition`, merging `<head>` and keeping history,
  hashes and scroll.
- **Prefetch:** links are fetched on hover or focus.
- **Persistence:** elements with `transition-persist` move into the new page
  intact.
- **Fallback:** it does a normal page load for non-HTML targets, other
  origins, `data-chz-reload` links, errors, or pages that don't include the
  router.
- **Events:** `chezstro:before-navigate` and `chezstro:page-load` fire on
  `document`.

Inline scripts in the new page run after each navigation. External module
scripts (`<script type="module" src>`) run only once per document, as
browsers never re-execute a module URL. Use `chezstro:page-load` for per-page
setup. Back and forward restore each page's scroll position.

`transition-name` sets `view-transition-name`, so matching elements on the
two pages morph into each other. Customise the animation with
`::view-transition-old(name)` / `::view-transition-new(name)` CSS.

### Fonts

```scheme
;; chezstro.config.ss
((fonts . (((name . "Inter") (css-variable . "--font-inter") (provider . google)
            (weights 400 700) (subsets latin) (fallbacks "system-ui" "sans-serif")))))
;; in a layout's head
(Font (@ (css-variable "--font-inter") (preload #t)))
```

`Font` writes `@font-face` rules for self-hosted files in `_assets/` and sets
the CSS variable. Google fonts are fetched once with curl and cached in
`.chezstro-cache/fonts/`; `(provider . local)` takes `(src ((path . "src/fonts/x.woff2") (weight . 400)) ...)`.

### Syntax highlighting

Fenced code blocks are highlighted at build time, with no client JavaScript.

````md
```js {2,4-5} title="src/app.js"
...
```
````

- **Fence options:** `{2,4-5}` marks lines, and `title=` adds a caption.
- **Languages:** Scheme/Racket/Lisp, JS/TS/JSX, JSON, CSS, HTML/XML/SVG,
  shell, Python, Rust, Go, C/C++, Java-family, YAML/TOML and diff. Any other
  language renders as plain text.
- **Themes:** chosen with `(code-theme . "ember")` in the config: `ember`
  (dark), `paper` (light), `auto` (follows the OS setting), or `none` to style
  the token classes (`.chz-code .k`, `.s`, `.c`, ...) yourself. The theme CSS
  is only added to pages that contain code.
- **Off switch:** `(highlight . #f)` turns highlighting off.
- **In pages:** use `(Code (@ (lang "scheme") (code ,src) (meta "{2}")))`, or
  `(code-block src "scheme")` / `(highlight-code src "scheme")` for the raw
  token list.

### Content collections

Markdown files with frontmatter, or `.ss` files holding a single alist, under
`src/content/<name>/`. Schemas in `src/content/config.ss` validate fields and
fill defaults. Types: `string number integer boolean date symbol any list
(list T)`. Builds fail with the file and field on bad content.

A collection can also come from a loader, and fields can refer to other
collections' entries:

```scheme
(define-collection posts (loader (glob "data/posts/**/*.md")) (author (reference authors)))
(define-collection authors (loader (file "data/authors.json")))
(define-collection releases
  (loader (lambda () (fetch-json "https://example.com/releases.json")) (max-age . 3600)))
```

`(get-entry (entry-ref post 'author))` follows a reference; the build fails
on one that points nowhere.

A **live collection** loads per request, in pages rendered on demand
(Astro's live collections):

```scheme
(define-collection products
  (loader (live-loader (lambda (filter) (fetch-json "https://shop.example/api/products"))
                       (lambda (id) (fetch-json (string-append "https://shop.example/api/products/" id)))))
  (title string))
```

`(get-live-collection 'products [filter])` and `(get-live-entry 'products id)`
read it; each call runs once per request, and a prerendered page can't.

### Helpers available to pages

`href` (applies `base`), `site-url`, `format-date` (`'long 'short 'iso
'rfc822`), `sort-by`, `take`, `slugify`, `md` / `md-inline` (Markdown string to
SXML), `json->string`, `alist-ref`, `config-ref`, `dev-mode?`, plus all of
`(chezscheme)`. `image-url` and `image-size` return a processed image's URL
and its intrinsic size.

## How it works

| Module | Role |
|---|---|
| `lib/chezstro/html.sls` | SXML to HTML/XML serializer |
| `lib/chezstro/markdown.sls` | Markdown (CommonMark subset + GFM tables/strikethrough) to SXML |
| `lib/chezstro/frontmatter.sls` | YAML-subset frontmatter |
| `lib/chezstro/components.sls` | component registry, slots, island expansion, style hoisting |
| `lib/chezstro/css.sls` | CSS selector scoping |
| `lib/chezstro/redirects.sls` | redirect config, pattern matching, redirect pages |
| `lib/chezstro/deploy.sls` | `_redirects`, `_headers` and `vercel.json` for static hosts |
| `lib/chezstro/scaffold.sls` | `chezstro new` templates and `chezstro add` config edits |
| `lib/chezstro/highlight.sls` | build-time syntax highlighting and themes |
| `lib/chezstro/images.sls` | image headers, variants, Image/Picture |
| `lib/chezstro/content.sls` | collections and schemas |
| `lib/chezstro/router.sls` | file-based routing |
| `lib/chezstro/build.sls` | the build pipeline; each page is compiled once into a procedure; middleware |
| `lib/chezstro/actions.sls` | actions: input checking, the `_actions/` endpoint, form results |
| `lib/chezstro/session.sls` | server-side sessions: memory and file stores |
| `lib/chezstro/server.sls` | HTTP dev/preview server over libc sockets (FFI); polling rebuild and live reload |
| `lib/chezstro/gzip.sls` | gzip through the system zlib (FFI) |
| `lib/chezstro/main.ss` | CLI |

## Development

```sh
just test        # all tests; `just test markdown` filters by group
just lint        # compile all libraries; any warning fails
just check-site  # chezstro check on the example
just check       # lint, test, check-site, docs-check, build the example
just docs-dev    # serve the documentation site in docs/
just dev         # serve examples/blog
just showcase-install && just showcase   # the showcase: every feature in one site
```

`examples/showcase` is SLAMBANG 2027, a festival site that uses every part
of chezstro: islands in all five frameworks, actions, sessions, a live
collection, streaming, a server island, i18n, a CSP and more. Its README maps
each feature to the file that uses it.

Known limits: the server has a 2 s read timeout per request head, and IPv6
zone ids (`fe80::1%en0`) are not supported. Nested CSS rules (`a { &:hover {} }`) are not scoped inside the block. Scoped styles are
combined into one sheet, so put `@import` in `public/` CSS instead. Without
ImageMagick, JPEGs with EXIF rotation are served unresized, because `cwebp`
and `sips` don't rotate pixels.

## License

chezstro is licensed under the [MIT License](LICENSE), the same license as Astro.
