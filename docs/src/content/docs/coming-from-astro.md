---
title: Coming from Astro
description: Each Astro feature and its chezstro counterpart.
section: Start here
order: 4
---
Most Astro features have a direct counterpart. Each row names the Astro feature and how to write it in chezstro.

| Astro | chezstro |
|---|---|
| `src/pages/about.astro` | `src/pages/about.ss`: forms evaluated top to bottom; the **last value** is the page (SXML) |
| Markdoc (`.mdoc`) | `.mdoc` pages and entries: tags mapped to components with `(markdoc (tags (callout . Callout)))`, `{% $variables %}`, `if`/`else`, `{% partial %}`, `{% table %}`, annotations; see [Markdoc](../markdoc/) |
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
| `import '../styles/global.css'`, Tailwind (`astro add tailwind`), Sass, PostCSS | `(Stylesheet (@ (src "global.css")))` for `src/styles/global.css`, under a hashed name; `chezstro add tailwind`; `.scss`, `postcss.config.mjs` and Tailwind run through Node with the project's packages; see [Stylesheets and Tailwind](../stylesheets/) |
| `is:global`, `is:inline`, `:global()` | `(style (@ (global)) ...)`, `(style (@ (inline)) ...)`, `:global(sel)` |
| `class:list` | `(class-list "a" (cons active? "on") #f)` |
| `getCollection` / `defineCollection` | `(get-collection "blog" pred)`, `(define-collection blog (title string) (draft boolean #f))` |
| Live collections (`getLiveCollection`, `getLiveEntry`) | `(loader (live-loader collection-proc entry-proc))`; `(get-live-collection 'products filter)`, `(get-live-entry 'products id)` in on-demand pages |
| `entry.render()` | `(render-entry e)`, `(entry-headings e)` |
| `client:load/idle/visible/media/only` | `(island (@ (component "X") (client "visible") (props ,alist)) fallback...)` |
| Shiki code highlighting, `<Code />` | built in at build time: fenced code is highlighted; `(Code (@ (lang "js") (code "...")))` |
| `redirects` config | `(redirects . (("/old" . "/new") ("/posts/[slug]" . "/blog/[slug]/") ("/go" . ((destination . "https://x.dev") (status . 302)))))`: meta-refresh pages in the build, real 3xx responses in `dev`/`preview`; dynamic sources expand from the pages built at the destination |
| `<ClientRouter />`, `transition:name`, `transition:persist` | `(ViewTransitions)` in `<head>` (native cross-document transitions, no JS) or `(ViewTransitions (@ (router #t)))` (client router with prefetch-on-hover); attributes `(transition-name "hero")`, `(transition-persist "player")` |
| `prefetch` config, `data-astro-prefetch`, `prefetch()` from `astro:prefetch` | `(prefetch . #t)` or `((prefetch-all . #t) (default-strategy . "viewport"))`, `(data-prefetch "tap")` on links, `import { prefetch } from '/_chezstro/prefetch.js'`; see [Prefetch](../prefetch/) |
| `csp` (`experimental.csp`) | `(csp . #t)`: a policy meta with SHA-256 hashes of each page's inline scripts and styles, plus `directives`, `script-resources`, `style-resources`, extra hashes; no `strictDynamic`, and the router loads pages normally under it, as `<ClientRouter />` can't use Astro's CSP either; see [Content Security Policy](../content-security-policy/) |
| Container API (`experimental_AstroContainer`) | `(open-container root)`, `render-component`, `render-page`, `render-page-html`, from `(chezstro container)`; see [Container API](../container-api/) |
| `i18n` routing, `Astro.currentLocale`, `getRelativeLocaleUrl`, fallback | `(i18n . ((locales "en" "fr") (default-locale . "en") (fallback . (("fr" . "en")))))`; pages in `src/pages/fr/`; `(current-locale)`, `(locale-url "fr" [path])`; hreflang alternates in the sitemap |
| Integrations API (`astro:config:setup`, `astro:build:done`, remark/rehype plugins, dev middleware) | `(integrations . ("src/integrations/x.ss" "sitemap"))`; a file evaluates to `(integration "name" 'config f 'build-start f 'transform-markdown f 'transform-html f 'build-done f 'dev-request f)`, and `'dev-toolbar-app` for a dev toolbar app (`addDevToolbarApp`) |
| On-demand rendering (`output: 'server'`, `export const prerender = false`, `Astro.request`, `Astro.cookies`, `Astro.redirect`, API routes) | `(output . server)` or `(define prerender #f)`; `request-query`, `request-header`, `request-cookie`, `request-form`, `set-status!`, `set-header!`, `set-cookie!`, `(redirect url)`, `(response body status headers)`; served by `chezstro dev`, `preview` and `serve` |
| Actions (`astro:actions`, `defineAction`, `accept: 'form'`, `Astro.getActionResult`, `ActionError`) | `src/actions.ss` with `(define-action 'name schema handler)`; `(action-url 'name)` for forms, `(action-result 'name)`, `(action-error 'code "msg")`; `_chezstro/actions.js` for scripts; see [Actions](../actions/) |
| Sessions (`Astro.session`, session drivers) | `(session-get 'k)`, `(session-set! 'k v)`, `(session-regenerate!)`, `(session-destroy!)`; `(session . ((driver . memory\|fs)))`; see [Sessions](../sessions/) |
| Middleware (`src/middleware.ts`, `onRequest`, `sequence`, `context.locals`, `next(rewrite)`) | `src/middleware.ss` with `(define (on-request next) ...)`; `(sequence a b)`, `(local-set! 'k v)` / `(local-ref 'k)`, `(next "/path")`; see [Middleware](../middleware/) |
| `@astrojs/react` / `preact` / `vue` / `svelte` / `solid-js` (server-rendered, hydrated; `.svelte` files and Solid JSX compiled in Node) | `(island (@ (component "Chart") (framework "react") (client "visible")))`, Node and the npm packages for the server render, and `(import-map . (("react" . "https://esm.sh/react@19") ...))` for the browser; see [Framework islands](../framework-islands/) |
| TypeScript and JSX components (`Chart.tsx`) | `src/islands/Chart.tsx` (or `.ts`, `.jsx`), compiled with esbuild in Node; local imports bundled, npm packages through the import map; see [TypeScript and JSX](../framework-islands/#typescript-and-jsx) |
| `<script>` in a component (bundled, TypeScript, npm imports) | `(Script (@ (src "main.ts")))` for `src/scripts/main.ts`: bundled with esbuild, npm packages included, under a hashed name; see [Scripts](../stylesheets/#scripts) |
| `@astrojs/sitemap` | built in: `sitemap.xml` is written when `site` is set |
| `@astrojs/rss` | `(rss-feed '((title . ...) (description . ...) (items . ...)))` in an endpoint |
| `astro-robots-txt`, analytics integrations (`@astrojs/partytown` aside) | `"robots"` and `"analytics"` (Plausible, Google, Umami, Fathom) in `integrations` |
| `<Image />`, `<Picture />` (`astro:assets`) | `(Image (@ (src "hero.jpg") (alt "...") (width 800) (widths (400 800))))`, `(Picture ...)`, plus `image-url` and `image-size` |
