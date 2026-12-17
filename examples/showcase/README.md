# SLAMBANG 2027: the chezstro showcase

A festival site for a festival that doesn't exist, built to use every part of
chezstro at once. Eight acts, three stages, a ticket shop, a live page that
streams, and islands in every framework chezstro supports.

## Run it

From the chezstro folder:

```sh
just showcase-install   # npm ci: React, Preact, Vue, Svelte, Solid, esbuild, Tailwind, Sass
just showcase           # chezstro dev on http://127.0.0.1:4321/
just showcase-check     # audit the links, then build dist/ and dist/_server
just showcase-email     # render the ticket email through the Container API
```

It needs Node.js for the islands, Tailwind and Sass, libsodium for the
server island (`brew install libsodium`), and chez-wasm for the Scheme island:
`just chez-wasm` copies a build of it from `../chez-wasm` (or `just chez-wasm
path/to/it`) into `.chez-wasm/`, which every `just` recipe uses. Outside `just`,
put chez-wasm's `bin/` on the `PATH` or set `CHEZSTRO_CHEZ_WASM` to its folder. The first build downloads the two
Google fonts into `.chezstro-cache/fonts/`; later builds work offline.

The site needs a server: the ticket shop, the live page, backstage and the
cart badge are rendered per request. Try them with `chezstro dev`, or after a
build with `chezstro preview examples/showcase`.
Backstage's password is `BACKSTAGE_PASSWORD` in `.env`. It has no default,
so the server won't start without it: `just showcase-install` writes a `.env`
from `.env.example` with a random password and prints it. The standalone
server reads the environment, not `.env`, as a production server would:
`BACKSTAGE_PASSWORD=... sh dist/_server/run`.

## Where each feature lives

| Feature | Where |
|---|---|
| Scheme pages, layouts, components, slots | `src/pages/index.ss`, `src/layouts/Base.ss`, `src/components/` |
| Markdown, MDX, Markdoc pages | `src/pages/built-with.md`, `about.mdx`, `faq.mdoc` (with a partial in `_faq/`) |
| An `.html` page, served at `/legacy/` as written (integrations' `transform-html` still runs) | `src/pages/legacy.html` |
| Dynamic routes, pagination | `src/pages/lineup/[slug].ss`, `src/pages/news/[...page].ss` |
| Endpoints | `rss.xml.ss` (`rss-feed`), `api/lineup.json.ss` (prerendered), `api/acts/[id].json.ss` (on demand) |
| Streaming (server-sent events) | `src/pages/api/pulse.ss`, read by the Solid island |
| Scoped CSS | `src/components/*.ss` (`(style ...)`) |
| Tailwind, Sass with a partial | `src/styles/global.css`, `src/styles/print.scss` + `_tokens.scss` |
| A bundled TypeScript script with an npm package | `src/scripts/main.ts` (canvas-confetti), `src/lib/dom.ts` |
| Self-hosted Google fonts | `fonts` in `chezstro.config.ss`, `Font` in `Base.ss` |
| Images: `Image`, `Picture`, AVIF and WebP, `image-url` | `src/assets/`, used across the pages |
| Syntax highlighting with titles and marked lines | `src/content/news/sound-check.md`, `lasers.md`, `built-with.md` |
| Collections: Markdown, `file` (JSON and Scheme), `glob`, a procedure with `max-age` | `src/content/config.ss`, `data/` |
| A live collection | `now-playing` in `src/content/config.ss`, read by `src/pages/live/index.ss` |
| References, drafts | sets → acts and stages, news → crew; `secret-guest.md` and `headliner-leak.md` show only in dev |
| Plain islands, `load`, `media`, `only` | `Countdown.ts` (with a Scheme server render in `src/components/Countdown.ss`), `MobileMenu.js`, `Visualizer.js` |
| React, Preact, Vue, Svelte, Solid islands | `LineupFilter.tsx`, `Applause.jsx`, `SongRequest.js`, `SetPlanner.svelte`, `LiveMeter.tsx` in `src/islands/` |
| A Scheme island, hydrated by chez-wasm | `FatePicker.ss` on the lineup page: rendered on the server, spun in the browser with the same `card` procedure |
| A server island with encrypted props | `CartBadge` in `src/components/SiteHeader.ss` |
| Actions from forms and from scripts | `src/actions.ss`; `tickets.ss` and `backstage/` post forms, `Applause.jsx` uses `/_chezstro/actions.js`, `SongRequest.js` fetches `/_actions/vote` |
| Sessions | the cart, and the crew login (`session-regenerate!`) |
| Middleware: headers, a guard, a rewrite | `src/middleware.ss` (`/backstage/`, `/surprise/`) |
| i18n with a fallback | `src/pages/fr/`, `LangSwitch.ss`, `locale-url` in the header |
| Redirects | `/tix`, `/artists/[slug]` in the config |
| View transitions, the client router, prefetch | `ViewTransitions` in `Base.ss`, `transition-name` on art and names, `prefetch` in the config |
| A Content Security Policy | `csp` in the config (built pages only; `SLAMBANG_NO_CSP=1` builds without it) |
| robots.txt, sitemap, Plausible analytics | `robots`, `analytics` and `integrations` in the config |
| Typed environment variables, a client one, a secret | `env` in the config; `.env.example` |
| An integration with every hook and a dev toolbar app | `src/integrations/festival.ss`, `src/toolbar/lineup/` |
| The Container API | `tools/ticket-email.ss` |
| A standalone production server | `(adapter . standalone)`: `BACKSTAGE_PASSWORD=... sh dist/_server/run` |

## Notes

- Under the Content Security Policy the client router loads pages normally,
  as Astro's does: a `<meta>` policy can't allow another page's inline code.
  `chezstro dev` has no policy, so the router works there; `SLAMBANG_NO_CSP=1 just showcase-check` builds without it.
- The cart badge's HTML arrives after the page, where the policy has no hash
  for an inline `<style>`, so its look lives in `global.css`.
- The artwork in `src/assets/` is generated, not photographed.
