#!chezscheme
;; chezstro-jvb
;; Client-side JavaScript shipped by chezstro. Pages get no JS by default;
;; the island runtime is only linked from pages that render an island.
(library (chezstro runtime)
  (export islands-runtime-js livereload-js router-js
          framework-adapters  ; chezstro-apz
          dev-toolbar-js  ; chezstro-2tg.4
          prefetch-js)  ; chezstro-ui2.6
  (import (chezscheme))

  ;; <chez-island component="X" client="load|idle|visible|media|only" props="{...}">
  ;; hydrates by importing ../_islands/X.js (relative to this script, so it
  ;; works under any base path) and calling its default export (el, props).
  (define islands-runtime-js "// chezstro island runtime
const style = document.createElement('style');
style.setAttribute('data-chz-runtime', '');  // chezstro-xm6: the router keeps it
style.textContent = 'chez-island{display:contents}';
document.head.appendChild(style);

class ChezIsland extends HTMLElement {
  connectedCallback() {
    const client = this.getAttribute('client') || 'load';
    const run = () => this.hydrate();
    if (client === 'idle') {
      'requestIdleCallback' in window ? requestIdleCallback(run) : setTimeout(run, 200);
    } else if (client === 'visible') {
      const io = new IntersectionObserver((entries) => {
        if (entries.some((e) => e.isIntersecting)) { io.disconnect(); run(); }
      }, { rootMargin: '200px' });
      this.io?.disconnect(); this.io = io;   // chezstro-hm4
      // display:contents has no box: observe what it holds (chezstro-ui2.5: not
      // a script, as Solid's hydration script is), or a sentinel
      const boxes = [...this.children].filter((c) => !['SCRIPT', 'STYLE', 'TEMPLATE', 'LINK', 'META'].includes(c.tagName));
      if (!boxes.length) { const s = document.createElement('span'); s.setAttribute('data-chz-sentinel', ''); this.append(s); boxes.push(s); }
      boxes.forEach((b) => io.observe(b));
    } else if (client === 'media') {
      const mq = matchMedia(this.getAttribute('media') || 'all');
      if (mq.matches) run();
      else mq.addEventListener('change', (e) => e.matches && run(), { once: true });
    } else {
      run();
    }
  }
  // chezstro-hm4: gone from the page (a client-router swap): unmounted, as
  // Astro does. A persisted island leaves and comes back in the same swap,
  // so it's still connected when this looks, and stays mounted.
  disconnectedCallback() {
    queueMicrotask(() => { if (!this.isConnected) this.teardown(); });
  }
  async teardown() {
    this.io?.disconnect(); this.io = null;
    if (!this.hydrated) return;
    await this.loading;
    if (this.isConnected || !this.hydrated) return;   // back, or remounted, meanwhile
    try { this.unmount?.(); } catch (err) { console.error(`[chezstro] island ${this.getAttribute('component')} failed to unmount`, err); }
    this.unmount = null;
    this.hydrated = false;
    this.removeAttribute('hydrated');
    // chezstro-zeh: its server HTML back (the framework emptied it), so an
    // island put back later hydrates that again
    this.innerHTML = this.initialHTML ?? '';
  }
  hydrate() {
    if (!this.isConnected) return;   // chezstro-hm4: an idle or media wait outlived the page
    // chezstro-ui2.4: one at a time, so a remount waits for a first hydrate
    if (this.hydrated) return this.loading;
    this.hydrated = true;
    this.querySelector(':scope > [data-chz-sentinel]')?.remove();
    if (this.initialHTML === undefined) this.initialHTML = this.innerHTML;   // before any await
    return (this.loading = this.load());
  }
  async load() {
    const t0 = performance.now();   // chezstro-wy2
    const name = this.getAttribute('component');
    const props = JSON.parse(this.getAttribute('props') || '{}');
    try {
      // chezstro-ui2.4: dev hot reload asks for the island's new module
      const v = window.__chzIslandVersion;
      const mod = await import(new URL(`../_islands/${name}.js${v ? `?v=${v}` : ''}`, import.meta.url));
      const framework = this.getAttribute('framework');
      let unmount;
      if (framework) {
        // chezstro-apz: a framework component, mounted by its adapter
        const adapter = await import(new URL(`./frameworks/${framework}.js`, import.meta.url));
        if (!this.isConnected) { this.hydrated = false; return; }   // chezstro-zeh: it left while loading
        unmount = await adapter.default(this, mod.default, props);
      } else {
        if (!this.isConnected) { this.hydrated = false; return; }   // chezstro-zeh
        unmount = await mod.default(this, props);
      }
      this.unmount = typeof unmount === 'function' ? unmount : null;   // chezstro-ui2.4
      this.setAttribute('hydrated', '');
      // chezstro-wy2: in dev, how long it took (ms), for the toolbar's audit
      if (window.__chezstroDev) this.setAttribute('client-render-time', String(Math.round(performance.now() - t0)));
    } catch (err) {
      console.error(`[chezstro] island ${name} failed to hydrate`, err);
    }
  }
  // chezstro-ui2.4: unmounted and mounted afresh from its new module (dev)
  async remount() {
    // not hydrated yet: its server HTML is the old module's, so it mounts instead
    if (!this.hydrated) return this.removeAttribute('ssr');
    await this.loading;
    try { this.unmount?.(); } catch (_) { /* it's going anyway */ }
    this.unmount = null;
    this.hydrated = false;
    this.removeAttribute('hydrated');
    this.removeAttribute('ssr');   // mounted, not hydrated, this time
    this.innerHTML = this.initialHTML ?? '';
    await this.hydrate();
  }
}
// chezstro-ui2.4
window.__chzRemountIslands = async (version) => {
  window.__chzIslandVersion = version;
  await Promise.all([...document.querySelectorAll('chez-island')].map((el) => el.remount()));
  window.__chzRouterForget?.();   // prefetched pages carry the old server HTML
};
if (!customElements.get('chez-island')) customElements.define('chez-island', ChezIsland);
")

  ;; Dev-only: poll the dev server for a new build id and reload.
  ;; chezstro-2tg.2: CSS-only changes swap stylesheets instead of reloading
  (define livereload-js
    "// chezstro dev live reload; a change to CSS only swaps the stylesheets
(() => {
  let current = null;   // \"<build> <last full build>\"
  let swapping = Promise.resolve();
  const isSheet = (el) => !el.closest('noscript')
    && (el.tagName === 'STYLE' || /(^|\\s)stylesheet(\\s|$)/i.test(el.rel) || (/(^|\\s)preload(\\s|$)/i.test(el.rel) && el.getAttribute('as') === 'style'));
  const pick = (doc) => [...doc.head.querySelectorAll('link, style')].filter(isSheet);
  // only what came from the server's HTML is replaced: a sheet a script or
  // island added (chezstro's own data-chz-runtime one too) stays
  const served = new WeakSet(pick(document).filter((el) => !el.hasAttribute('data-chz-runtime')));
  const fromServer = (el) => (window.__chzRouterManages ? window.__chzRouterManages(el) : served.has(el)) && !el.hasAttribute('data-chz-runtime');
  const adopt = (node) => { served.add(node); if (window.__chzRouterAdopt) window.__chzRouterAdopt(node); };
  // pages the router prefetched before the change carry the old styles
  const forgetPrefetched = () => window.__chzRouterForget && window.__chzRouterForget();
  async function hotCss(n) {
    const res = await fetch(location.href, { cache: 'no-store' });
    // an error page (a 500 from an on-demand page, say) is shown by reloading
    if (!(res.ok || res.status === 404) || !/html/.test(res.headers.get('content-type') || '')) throw new Error('reload');
    const fresh = new DOMParser().parseFromString(await res.text(), 'text/html');
    const old = pick(document).filter(fromServer);
    const loads = pick(fresh).map((el) => {
      const node = document.importNode(el, true);
      if (node.tagName === 'LINK') {
        const u = new URL(node.getAttribute('href'), location.href);
        if (u.origin === location.origin) { u.searchParams.set('chz', n); node.href = u.href; }
        const done = new Promise((ok) => { node.addEventListener('load', ok); node.addEventListener('error', ok); setTimeout(ok, 2000); });
        document.head.appendChild(node);
        adopt(node);
        return done;
      }
      document.head.appendChild(node);
      adopt(node);
      return null;
    });
    // the old sheets go once the new ones loaded, so nothing flashes unstyled
    await Promise.all(loads.filter(Boolean));
    old.forEach((el) => el.remove());
    forgetPrefetched();
  }
  async function poll() {
    try {
      const res = await fetch('/__chezstro/build-id', { cache: 'no-store' });
      const id = await res.text();
      if (current === null) current = id;
      else if (id !== current) {
        const [n, full, islands, css] = id.split(' ');
        const [, was, islandsWas, cssWas] = current.split(' ');
        current = id;
        // the dev error page comes back on any change, CSS too
        if (full === undefined || full !== was || window.__chzErrorPage) return location.reload();
        // chezstro-ui2.4: only islands changed: they're mounted afresh, the page stays
        if (islands !== islandsWas) {
          if (!window.__chzRemountIslands) return location.reload();
          swapping = swapping.then(() => window.__chzRemountIslands(n)).then(() => console.debug('[chezstro] islands updated')).catch(() => location.reload());
        }
        // both may have changed between two polls
        if (islands === islandsWas || css !== cssWas)
        swapping = swapping.then(() => hotCss(n)).then(() => console.debug('[chezstro] CSS updated')).catch(() => location.reload());
      }
    } catch (_) { /* server restarting */ }
    setTimeout(poll, 700);
  }
  poll();
})();
")
  ;; chezstro-ui2.6
  ;; Prefetch without the client router, like Astro's prefetch config.
  (define prefetch-js
    "// chezstro prefetch: pages a link points to are fetched ahead of the click,
// on hover, tap, when the link comes into view, or at load. Links opt in
// with data-prefetch (=\"hover\", \"tap\", \"viewport\", \"load\", or empty for the
// default); with prefetch-all every same-site link does, and
// data-prefetch=\"false\" opts one out. Scripts can import { prefetch }.
const meta = document.querySelector('meta[name=\"chezstro-prefetch\"]');
const [defaultStrategy = 'hover', scope] = (meta ? meta.content : '').split(' ');
const done = new Set([location.href.split('#')[0]]);
const slow = () => {
  const c = navigator.connection;
  return !!c && (c.saveData || /2g/.test(c.effectiveType || ''));
};
export function prefetch(url, { ignoreSlowConnection = false } = {}) {
  let u;
  try { u = new URL(url, location.href); } catch (_) { return; }
  u.hash = '';
  if (u.origin !== location.origin || !/^https?:$/.test(u.protocol) || done.has(u.href)) return;
  if (!ignoreSlowConnection && slow()) return;
  done.add(u.href);
  const link = document.createElement('link');
  // Safari has no <link rel=prefetch>: a low-priority fetch fills the HTTP cache
  if (link.relList && link.relList.supports && link.relList.supports('prefetch')) {
    link.rel = 'prefetch';
    link.href = u.href;
    document.head.appendChild(link);
  } else {
    fetch(u.href, { priority: 'low', credentials: 'same-origin' }).catch(() => {});
  }
}
const strategies = ['hover', 'tap', 'viewport', 'load'];
let warned = false;
function strategyOf(a) {
  if (!a.href || a.target === '_blank' || a.hasAttribute('download')) return null;
  const v = a.dataset.prefetch;
  if (v === 'false') return null;
  if (v === undefined) return scope === 'all' ? defaultStrategy : null;
  if (v === '') return defaultStrategy;
  if (!strategies.includes(v) && !warned) {
    warned = true;
    console.warn(`[chezstro] data-prefetch=\"${v}\" isn't one of ${strategies.join(', ')} (or \"false\")`);
  }
  return v;
}
// an HTML link only: an SVG <a> has no plain href or target
const anchorOf = (e) => {
  const a = e.target instanceof Element ? e.target.closest('a[href]') : null;
  return a instanceof HTMLAnchorElement ? a : null;
};
let hoverTimer = null;
let hoverLink = null;
document.addEventListener('mouseover', (e) => {
  const a = anchorOf(e);
  // entering a child of the link the timer is for keeps it
  if (!a || a === hoverLink || strategyOf(a) !== 'hover') return;
  clearTimeout(hoverTimer);
  hoverLink = a;
  hoverTimer = setTimeout(() => { hoverLink = null; prefetch(a.href); }, 80);
}, { passive: true });
// moving between a link's own children keeps the timer
document.addEventListener('mouseout', (e) => {
  const a = anchorOf(e);
  if (!a || !(e.relatedTarget instanceof Node) || !a.contains(e.relatedTarget)) { clearTimeout(hoverTimer); hoverLink = null; }
}, { passive: true });
document.addEventListener('focusin', (e) => {
  const a = anchorOf(e);
  if (a && strategyOf(a) === 'hover') prefetch(a.href);
});
for (const type of ['touchstart', 'mousedown']) {
  document.addEventListener(type, (e) => {
    const a = anchorOf(e);
    if (a && ['tap', 'hover'].includes(strategyOf(a))) prefetch(a.href);
  }, { passive: true });
}
const seen = new WeakSet();
const loaded = () => document.readyState === 'complete';
const io = 'IntersectionObserver' in window ? new IntersectionObserver((entries) => {
  for (const en of entries) {
    // its strategy may have changed since it was observed
    if (en.isIntersecting) { io.unobserve(en.target); if (strategyOf(en.target) === 'viewport') prefetch(en.target.href); }
  }
}) : null;
function scan() {
  // \"load\" means after the page's own loading
  if (!loaded()) return;
  for (const a of document.querySelectorAll('a[href]')) {
    if (seen.has(a) || !(a instanceof HTMLAnchorElement)) continue;
    seen.add(a);
    const s = strategyOf(a);
    if (s === 'viewport' && io) io.observe(a);
    else if (s === 'load') (window.requestIdleCallback || setTimeout)(() => prefetch(a.href));
  }
}
let queued = false;
new MutationObserver((records) => {
  // a link whose href or data-prefetch changed is looked at again
  for (const r of records) if (r.type === 'attributes') seen.delete(r.target);
  if (queued) return;
  queued = true;
  setTimeout(() => { queued = false; scan(); }, 100);
}).observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['href', 'data-prefetch'] });
if (loaded()) scan();
else addEventListener('load', scan, { once: true });
")

    ;; chezstro-n2v
  ;; Opt-in client router (ViewTransitions with router #t): same-origin link
  ;; navigation through document.startViewTransition, hover prefetch,
  ;; data-chz-persist elements. Falls back to a normal load on any error or
  ;; when the target page did not opt in.
  (define router-js "// chezstro client router: same-origin navigation with view transitions,
// hover prefetch and persistent elements. Opt-in per layout.
const cache = new Map();
window.__chzRouterForget = () => cache.clear();   // chezstro-2tg.2
let current = location.pathname + location.search;
// Head nodes that came from server HTML; others (added by scripts, e.g. the
// island runtime's style) are never removed.
const managed = new WeakSet([...document.head.children].filter((el) => !el.hasAttribute('data-chz-runtime')));
// chezstro-2tg.2: dev's hot CSS swaps head nodes; they stay the router's to manage
window.__chzRouterManages = (el) => managed.has(el);
window.__chzRouterAdopt = (el) => managed.add(el);

// chezstro-ui2.8: a CSP <meta> can only tighten, so another page's inline
// scripts and styles couldn't run here: links load normally
const underCsp = !!document.querySelector('meta[http-equiv=\"content-security-policy\" i]');
const eligible = (a, prefetching) => {
  if (underCsp && !prefetching) return null;   // fetching ahead is still fine
  if (!a || !a.href || a.hasAttribute('download') || a.hasAttribute('data-chz-reload')) return null;
  if (a.target && a.target !== '_self') return null;
  const url = new URL(a.href, location.href);
  if (url.origin !== location.origin) return null;
  if (!/^https?:$/.test(url.protocol)) return null;
  // non-HTML endpoints (rss.xml, images, ...) load normally
  if (/\\.[a-z0-9]+$/i.test(url.pathname) && !/\\.html?$/i.test(url.pathname)) return null;
  return url;
};

const load = (url) => {
  const key = url.pathname + url.search;
  if (!cache.has(key)) {
    cache.set(key, fetch(url, { headers: { accept: 'text/html' } }).then(async (res) => {
      const type = res.headers.get('content-type') || '';
      if (!type.includes('text/html')) throw new Error('not html');
      return { html: await res.text(), url: new URL(res.url), ok: res.ok };
    }).catch((err) => { cache.delete(key); throw err; }));
  }
  return cache.get(key);
};

const recreate = (old) => {
  const s = document.createElement('script');
  for (const at of old.attributes) s.setAttribute(at.name, at.value);
  s.textContent = old.textContent;
  return s;
};

const syncHead = (doc) => {
  const keep = new Set();
  const existing = new Map();
  for (const el of document.head.children) existing.set(el.outerHTML, el);
  let anchor = null; // keep the new page's order among managed nodes
  for (const el of [...doc.head.children]) {
    const found = existing.get(el.outerHTML);
    if (found && managed.has(found)) { keep.add(found); anchor = found; continue; }
    const node = el.tagName === 'SCRIPT' ? recreate(el) : el.cloneNode(true);
    if (anchor) anchor.after(node); else document.head.prepend(node);
    managed.add(node);
    keep.add(node);
    anchor = node;
  }
  for (const el of [...document.head.children]) if (managed.has(el) && !keep.has(el)) el.remove();
};

// chezstro-czf: remember each entry's scroll position for back/forward
history.scrollRestoration = 'manual';
let scrollTimer;
const saveScroll = () => {
  clearTimeout(scrollTimer);
  history.replaceState({ ...(history.state || {}), chz: true, scroll: scrollY }, '');
};
addEventListener('scroll', () => { clearTimeout(scrollTimer); scrollTimer = setTimeout(saveScroll, 120); }, { passive: true });

const swap = (doc, url, push, scroll) => {
  const carried = [];
  for (const el of document.querySelectorAll('[data-chz-persist]')) {
    const twin = doc.querySelector(`[data-chz-persist=\"${CSS.escape(el.getAttribute('data-chz-persist'))}\"]`);
    if (twin) { twin.replaceWith(el); carried.push(el); }
  }
  document.title = doc.title;
  syncHead(doc);
  document.body.replaceWith(document.adoptNode(doc.body));
  // scripts in persisted elements already ran; do not run them again
  for (const old of document.body.querySelectorAll('script')) {
    if (!carried.some((el) => el.contains(old))) old.replaceWith(recreate(old));
  }
  if (push) history.pushState({ chz: true }, '', url);
  current = url.pathname + url.search;
  if (url.hash) document.getElementById(decodeURIComponent(url.hash.slice(1)))?.scrollIntoView();
  else scrollTo(0, push ? 0 : (scroll || 0));
};

let navSeq = 0;
const navigate = async (url, push, scroll) => {
  if (push) saveScroll(); else clearTimeout(scrollTimer);
  document.dispatchEvent(new CustomEvent('chezstro:before-navigate', { detail: { url } }));
  let page;
  const seq = ++navSeq; // a newer navigation wins
  try { page = await load(url); } catch { if (seq === navSeq) location.href = url.href; return; }
  if (seq !== navSeq) return;
  if (!page.ok) cache.delete(url.pathname + url.search); // do not keep error pages
  const doc = new DOMParser().parseFromString(page.html, 'text/html');
  if (!doc.querySelector('meta[name=\"chezstro-router\"]')) {
    const full = new URL(page.url.href); full.hash = url.hash; location.href = full.href; return;
  }
  const finalUrl = new URL(page.url.href); finalUrl.hash = url.hash;
  const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
  if (document.startViewTransition && !reduce) {
    await document.startViewTransition(() => swap(doc, finalUrl, push, scroll)).finished.catch(() => {});
  } else {
    swap(doc, finalUrl, push, scroll);
  }
  document.dispatchEvent(new CustomEvent('chezstro:page-load', { detail: { url: finalUrl } }));
};

document.addEventListener('click', (e) => {
  if (e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
  const a = e.target instanceof Element ? e.target.closest('a[href]') : null;
  const url = eligible(a);
  if (!url) return;
  // in-page anchors, including a bare href=\"#\"
  if (url.pathname + url.search === current && (url.hash || a.getAttribute('href').trim().startsWith('#'))) return;
  e.preventDefault();
  navigate(url, true);
});

const prefetch = (e) => {
  const a = e.target instanceof Element ? e.target.closest('a[href]') : null;
  const url = eligible(a, true);
  if (url && url.pathname + url.search !== current) load(url).catch(() => {});
};
document.addEventListener('pointerover', prefetch, { passive: true });
document.addEventListener('focusin', prefetch);

addEventListener('popstate', () => {
  const url = new URL(location.href);
  if (url.pathname + url.search === current) return; // hash-only change
  navigate(url, false, history.state && history.state.scroll);
});

history.replaceState({ ...(history.state || {}), chz: true, scroll: scrollY }, '');
")
    ;; chezstro-apz
  ;; Client-side mounting for framework islands. Package names resolve via
  ;; the page's import map ((import-map . (("react" . "https://...")))).
  (define framework-adapters
    ;; chezstro-2tg.1: an island rendered on the server (ssr attribute) hydrates
    '(("react" . "import { createElement } from 'react';
import { createRoot, hydrateRoot } from 'react-dom/client';
export default (el, Component, props) => {
  // chezstro-ui2.14: the server's useId prefix
  const options = el.hasAttribute('prefix') ? { identifierPrefix: el.getAttribute('prefix') } : undefined;
  let root;
  if (el.hasAttribute('ssr')) root = hydrateRoot(el, createElement(Component, props), options);
  else { el.textContent = ''; root = createRoot(el, options); root.render(createElement(Component, props)); }
  return () => root.unmount();   // chezstro-ui2.4
};
")
      ("preact" . "import { h, render, hydrate } from 'preact';
export default (el, Component, props) => {
  if (el.hasAttribute('ssr')) hydrate(h(Component, props), el);
  else { el.textContent = ''; render(h(Component, props), el); }
  return () => render(null, el);   // chezstro-ui2.4
};
")
      ("vue" . "import { createApp, createSSRApp } from 'vue';
export default (el, Component, props) => {
  let app;
  if (el.hasAttribute('ssr')) app = createSSRApp(Component, props);
  else { el.textContent = ''; app = createApp(Component, props); }
  app.mount(el);
  return () => app.unmount();   // chezstro-ui2.4
};
")
      ;; chezstro-ui2.5: Svelte and Solid hydrate what the server rendered
      ("svelte" . "import { mount, hydrate, unmount } from 'svelte';
export default (el, Component, props) => {
  const idPrefix = (el.getAttribute('prefix') || '').replace(/-$/, '') || undefined;   // as on the server
  let c;
  if (el.hasAttribute('ssr')) c = hydrate(Component, { target: el, props, idPrefix });
  else { el.textContent = ''; c = mount(Component, { target: el, props, idPrefix }); }
  return () => unmount(c);
};
")
      ("solid" . "import { createComponent } from 'solid-js';
import { render, hydrate } from 'solid-js/web';
export default (el, Component, props) => {
  const renderId = el.getAttribute('prefix') || undefined;
  if (el.hasAttribute('ssr')) {
    // Solid's hydration state (the server's script made it): a click marks
    // it done, and the next island would render instead, so it's reopened;
    // what's hydrated stays in completed, so its clicks aren't queued again
    const hy = (window._$HY ||= { r: {}, fe() {} });
    hy.done = false;
    hy.events ||= [];
    hy.completed ||= new WeakSet();
    hy.r ||= {};
    return hydrate(() => createComponent(Component, props), el, { renderId });
  }
  el.textContent = ''; return render(() => createComponent(Component, props), el, { renderId });
};
")))

  ;; chezstro-2tg.4
  (define dev-toolbar-js
    "// chezstro dev toolbar (dev only): islands, an audit, page info
(() => {
  if (window.__chzToolbar) return;
  window.__chzToolbar = true;
  const KEY = 'chezstro-toolbar-hidden';
  const host = document.createElement('chezstro-dev-toolbar');
  const root = host.attachShadow({ mode: 'open' });
  root.innerHTML = `<style>
    :host { all: initial; }
    .bar { position: fixed; bottom: 12px; left: 50%; transform: translateX(-50%); z-index: 2147483646;
      display: flex; gap: 2px; padding: 4px; border-radius: 999px; background: #1d1a16; color: #f4ead8;
      font: 13px/1 ui-sans-serif, system-ui, sans-serif; box-shadow: 0 4px 18px rgba(0,0,0,.35); }
    .bar button, .panel:not(.app) button { all: unset; position: relative; cursor: pointer; padding: 7px 12px; border-radius: 999px; color: inherit; }
    .bar button:hover, .bar button[aria-pressed=true] { background: #3a332b; }
    .bar button:focus-visible, .panel:not(.app) button:focus-visible { outline: 2px solid #ff8a65; }
    .count { display: inline-block; min-width: 1.4em; margin-left: 4px; padding: 1px 5px; border-radius: 999px;
      background: #ff8a65; color: #1d1a16; font-size: 11px; text-align: center; }
    .panel { position: fixed; bottom: 60px; left: 50%; transform: translateX(-50%); z-index: 2147483646;
      width: min(560px, calc(100vw - 24px)); max-height: 50vh; overflow: auto; padding: 14px 16px; border-radius: 10px;
      background: #1d1a16; color: #f4ead8; font: 13px/1.5 ui-sans-serif, system-ui, sans-serif; box-shadow: 0 4px 18px rgba(0,0,0,.35); }
    .panel:not(.app) h2 { margin: 0 0 8px; font-size: 13px; color: #ff8a65; }
    .panel:not(.app) ul { margin: 0; padding: 0; list-style: none; }
    .panel:not(.app) li { padding: 6px 0; border-top: 1px solid #3a332b; }
    .panel:not(.app) li button { padding: 0; border-radius: 0; text-decoration: underline; }
    .panel:not(.app) code { font: 12px ui-monospace, Menlo, monospace; color: #ffd8c9; }
    .panel:not(.app) dl { display: grid; grid-template-columns: auto 1fr; gap: 4px 12px; margin: 0; }
    .panel:not(.app) dt { color: #b9ab95; }
    .panel:not(.app) dd { margin: 0; }
    .panel:not(.app) h3 { position: sticky; top: -14px; margin: 10px -16px 0; padding: 6px 16px; background: #1d1a16; font-size: 12px; color: #b9ab95; }
    .badge { margin-left: 6px; padding: 1px 7px; border-radius: 999px; background: #ff8a65; color: #1d1a16; font-size: 11px; font-weight: normal; }
    .badge.ok { background: #7bc47f; }
    .finding p { margin: 4px 0 0; }
    .finding .desc { color: #b9ab95; }
    .finding .code { color: #8a7d6a; font-size: 11px; }
    .hidden { display: none; }
    .dot { position: absolute; top: 3px; right: 3px; width: 7px; height: 7px; border-radius: 50%; background: #8fd0ff; }
    .dot[data-level=warning] { background: #ffd166; }
    .dot[data-level=error] { background: #ff4d4d; }
    .dot[hidden] { display: none; }
    .icon { display: inline-flex; width: 16px; height: 16px; vertical-align: middle; }
    .icon svg { width: 16px; height: 16px; }
  </style>
  <div class=\"bar\" role=\"toolbar\" aria-label=\"chezstro dev toolbar\">
    <button data-tab=\"islands\" aria-pressed=\"false\">Islands<span class=\"count\" data-n=\"islands\" aria-hidden=\"true\">0</span></button>
    <button data-tab=\"audit\" aria-pressed=\"false\">Audit<span class=\"count\" data-n=\"audit\" aria-hidden=\"true\">0</span></button>
    <button data-tab=\"info\" aria-pressed=\"false\">Info</button>
    <button data-hide aria-label=\"Hide the toolbar\" title=\"Hide the toolbar (chezstroToolbar() in the console brings it back)\">×</button>
  </div>
  <div class=\"panel hidden\" role=\"region\" aria-label=\"chezstro dev toolbar panel\" tabindex=\"-1\"></div>`;
  const bar = root.querySelector('.bar');
  const panel = root.querySelector('.panel');
  let open = null;
  const outlines = [];

  const esc = (s) => String(s).replace(/[&<>\"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '\"': '&quot;' }[c]));
  const describe = (el) => {
    const tag = el.tagName.toLowerCase();
    const id = el.id ? '#' + el.id : '';
    const cls = el.classList.length ? '.' + [...el.classList].slice(0, 2).join('.') : '';
    return tag + id + cls;
  };

  // chezstro-ui2.9: integrations' apps, a button each and a panel of their own
  const apps = new Map();
  for (const a of (window.__chezstroDev || {}).apps || []) {
    const tab = 'app:' + a.id;
    const b = document.createElement('button');
    b.dataset.tab = tab;
    b.setAttribute('aria-pressed', 'false');
    b.setAttribute('aria-label', a.name);
    b.title = a.name;
    b.innerHTML = (a.icon ? (a.icon.trim().startsWith('<') ? `<span class=icon aria-hidden=true>${a.icon}</span>` : esc(a.icon)) : esc(a.name))
      + '<span class=dot hidden></span>';
    bar.insertBefore(b, bar.querySelector('[data-hide]'));
    const canvas = document.createElement('div');
    canvas.className = 'panel app hidden';   // the toolbar's own styles stay off it
    canvas.innerHTML = `<p data-starting>Starting ${esc(a.name)}…</p>`;
    canvas.setAttribute('role', 'region');
    canvas.setAttribute('aria-label', a.name);
    canvas.tabIndex = -1;
    root.appendChild(canvas);
    const app = { ...a, canvas, listeners: [], on: false, started: false };
    app.api = {
      id: a.id,
      name: a.name,
      onToggled: (cb) => { app.listeners.push(cb); },
      toggleState: ({ state } = {}) => { const want = state ?? open !== tab; if (want !== (open === tab)) { open = want ? tab : null; render(); } },
      toggleNotification: ({ state = true, level = 'info' } = {}) => { const d = b.querySelector('.dot'); d.hidden = !state; d.dataset.level = level; },
    };
    apps.set(tab, app);
  }
  // each on its own: one that never finishes doesn't hold up the others
  function startApps() {
    for (const app of apps.values()) {
      if (!app.started) { app.started = true; startApp(app); }
    }
  }
  async function startApp(app) {
      try {
        const mod = await import(`/__chezstro/toolbar/${encodeURIComponent(app.id)}/${encodeURIComponent(app.file)}`);
        const def = mod.default || mod;
        if (typeof def.init !== 'function') throw new Error('its module needs a default export with init(canvas, app)');
        app.canvas.querySelector(':scope > [data-starting]')?.remove();
        await def.init(app.canvas, app.api);
      } catch (err) {
        console.error(`[chezstro] toolbar app ${app.id} failed to start`, err);
        app.canvas.innerHTML = `<h2>${esc(app.name)}</h2><p>This app failed to start: <code>${esc(err && err.message || err)}</code>. See the console.</p>`;
        app.api.toggleNotification({ level: 'error' });
      }
  }

  function islands() {
    return [...document.querySelectorAll('chez-island, chez-server-island')];
  }

  // chezstro-wy2
  // The audit: Astro's accessibility and performance rules (from its dev
  // toolbar, MIT), and chezstro's own. A finding: { el, cat, code, title,
  // msg, desc }; an element can have several, one per rule.
  const A11Y_REQUIRED = { a: ['href'], area: ['alt', 'aria-label', 'aria-labelledby'], html: ['lang'], iframe: ['title'],
    img: ['alt'], object: ['title', 'aria-label', 'aria-labelledby'] };
  const MAYBE_INTERACTIVE = { a: 'href', input: 'type', audio: 'controls', img: 'usemap', object: 'usemap', video: 'controls' };
  const INTERACTIVE = ['button', 'details', 'embed', 'iframe', 'label', 'select', 'textarea', 'a', 'input', 'audio', 'img', 'object', 'video'];
  const NON_INTERACTIVE_ROLES = ('alert alertdialog application article banner cell columnheader complementary contentinfo definition dialog '
    + 'directory document feed figure form group heading image img list listitem log main marquee math navigation none note '
    + 'presentation region row rowgroup rowheader search status tabpanel term timer toolbar tooltip').split(' ');
  const IMPLICIT = { a: 'link', area: 'link', article: 'article', aside: 'complementary', body: 'document', button: 'button',
    datalist: 'listbox', dd: 'definition', dfn: 'term', dialog: 'dialog', details: 'group', dt: 'term', fieldset: 'group',
    figure: 'figure', form: 'form', h1: 'heading', h2: 'heading', h3: 'heading', h4: 'heading', h5: 'heading', h6: 'heading',
    hr: 'separator', img: 'image', li: 'listitem', link: 'link', main: 'main', menu: 'list', meter: 'meter', nav: 'navigation',
    ol: 'list', option: 'option', optgroup: 'group', output: 'status', progress: 'progressbar', section: 'region', summary: 'button',
    table: 'table', tbody: 'rowgroup', textarea: 'textbox', tfoot: 'rowgroup', thead: 'rowgroup', tr: 'row', ul: 'list' };
  const INPUT_ROLE = { button: 'button', image: 'button', reset: 'button', submit: 'button', checkbox: 'checkbox', radio: 'radio',
    range: 'slider', number: 'spinbutton', email: 'textbox', search: 'searchbox', tel: 'textbox', text: 'textbox', url: 'textbox' };
  const ROLE_EXCEPTIONS = { ul: ['listbox', 'menu', 'menubar', 'radiogroup', 'tablist', 'tree', 'treegrid'],
    ol: ['listbox', 'menu', 'menubar', 'radiogroup', 'tablist', 'tree', 'treegrid'],
    li: ['menuitem', 'option', 'row', 'tab', 'treeitem'], table: ['grid'], td: ['gridcell'], fieldset: ['radiogroup', 'presentation'] };
  const ARIA_ATTRIBUTES = ('activedescendant atomic autocomplete busy checked colcount colindex colspan controls current describedby '
    + 'details disabled dropeffect errormessage expanded flowto grabbed haspopup hidden invalid keyshortcuts label labelledby level '
    + 'live modal multiline multiselectable orientation owns placeholder posinset pressed readonly relevant required roledescription '
    + 'rowcount rowindex rowspan selected setsize sort valuemax valuemin valuenow valuetext'
    + ' description braillelabel brailleroledescription colindextext rowindextext').split(' ');   // chezstro-1a6: ARIA 1.3
  const ARIA_ROLES = ('alert alertdialog application article banner blockquote button caption cell checkbox code columnheader '
    + 'combobox command complementary composite contentinfo definition deletion dialog directory document emphasis feed figure '
    + 'form generic grid gridcell group heading image img input insertion landmark link list listbox listitem log main marquee '
    + 'math meter menu menubar menuitem menuitemcheckbox menuitemradio navigation none note option paragraph presentation '
    + 'progressbar radio radiogroup range region roletype row rowgroup rowheader scrollbar search searchbox section sectionhead '
    + 'select separator slider spinbutton status strong structure subscript superscript switch tab table tablist tabpanel term '
    + 'textbox time timer toolbar tooltip tree treegrid treeitem widget window'
    // chezstro-1a6: DPUB-ARIA and Graphics ARIA
    + ' doc-abstract doc-acknowledgments doc-afterword doc-appendix doc-backlink doc-biblioentry doc-bibliography doc-biblioref'
    + ' doc-chapter doc-colophon doc-conclusion doc-cover doc-credit doc-credits doc-dedication doc-endnote doc-endnotes'
    + ' doc-epigraph doc-epilogue doc-errata doc-example doc-footnote doc-foreword doc-glossary doc-glossref doc-index'
    + ' doc-introduction doc-noteref doc-notice doc-pagebreak doc-pagefooter doc-pageheader doc-pagelist doc-part doc-preface'
    + ' doc-prologue doc-pullquote doc-qna doc-subtitle doc-tip doc-toc graphics-document graphics-object graphics-symbol').split(' ');
  // the states a role can't do without (ARIA 1.2), on an explicit role
  const ROLE_REQUIRED = { checkbox: ['aria-checked'], combobox: ['aria-controls', 'aria-expanded'], heading: ['aria-level'],
    menuitemcheckbox: ['aria-checked'], menuitemradio: ['aria-checked'], meter: ['aria-valuenow'], radio: ['aria-checked'],
    scrollbar: ['aria-controls', 'aria-valuenow'], slider: ['aria-valuenow'], switch: ['aria-checked'] };

  const tagOf = (el) => el.localName;
  // chezstro-1a6: the state an element already gives the role it's given
  const native = (el, attr) => ({
    'aria-checked': tagOf(el) === 'input' && ['checkbox', 'radio'].includes(el.type),
    'aria-valuenow': ['meter', 'progress'].includes(tagOf(el)) || (tagOf(el) === 'input' && ['range', 'number'].includes(el.type)),
    'aria-level': /^h[1-6]$/.test(tagOf(el)),
  })[attr];
  const blank = (s) => !s || !s.trim();
  const textOf = (el) => el.innerText ?? el.textContent;   // chezstro-1a6: SVG has no innerText
  const isInteractive = (el) => (tagOf(el) in MAYBE_INTERACTIVE ? el.hasAttribute(MAYBE_INTERACTIVE[tagOf(el)]) : true);
  const hasName = (el) => el.hasAttribute('aria-label') || el.hasAttribute('aria-labelledby');
  const conditionalRole = (el) => {
    switch (tagOf(el)) {
      case 'a': return el.hasAttribute('href') ? 'link' : null;
      case 'aside': return !el.parentElement?.closest('article, aside, nav, section') || hasName(el) ? 'complementary' : null;
      case 'img': return el.getAttribute('alt') === '' ? null : 'image';
      case 'section': return hasName(el) ? 'region' : null;
    }
  };
  const implicitRole = (el) => (tagOf(el) === 'input' ? INPUT_ROLE[el.getAttribute('type') || 'text']
    : ['a', 'aside', 'img', 'section'].includes(tagOf(el)) ? conditionalRole(el) : IMPLICIT[tagOf(el)]);
  const labelledText = (el) => (el.getAttribute('aria-labelledby') || '').split(' ')
    .some((id) => id && !blank(document.getElementById(id) && textOf(document.getElementById(id))));
  const hiddenByDetails = (el) => {
    for (let p = el.parentElement; p; p = p.parentElement) {
      if (p.localName === 'details' && !p.open && !el.closest('summary')?.parentElement?.isSameNode(p)) return true;
    }
    return false;
  };
  const yOf = (el) => { let y = 0; for (let e = el; e; e = e.offsetParent) y += e.offsetTop; return y; };
  const external = (src) => /^(?:[a-z+]+:)?\\/\\//i.test(src);
  const bytesOf = (img) => {
    const e = performance.getEntriesByName(img.currentSrc || img.src, 'resource').pop();
    return e ? (e.decodedBodySize || e.encodedBodySize || e.transferSize || 0) : 0;
  };
  const kb = (n) => Math.round(n / 1024) + ' KB';

  // [category, code, selector, match (el => truthy, or a message), title, message, description]
  const RULES = [
    ['a11y', 'a11y-accesskey', '[accesskey]', null, 'Avoid using `accesskey`',
      'The `accesskey` attribute can cause accessibility issues. The shortcuts can conflict with the browser\\'s or operating system\\'s shortcuts, and they are difficult for users to discover and use.'],
    ['a11y', 'a11y-aria-activedescendant-has-tabindex', '[aria-activedescendant]', (el) => el.tabIndex < 0,   // can't be tabbed to
      'Elements with attribute `aria-activedescendant` must be tabbable',
      'Element with the `aria-activedescendant` attribute must either have an inherent `tabindex` or declare `tabindex` as an attribute.'],
    ['a11y', 'a11y-aria-attributes', ':is(meta, html, script, style)[role]', (el) => [...el.attributes].some((a) => a.name.startsWith('aria-')),
      'Element does not support ARIA roles.', 'Elements like `meta`, `html`, `script`, `style` do not support having ARIA roles.'],
    ['a11y', 'a11y-autofocus', '[autofocus]', null, 'Avoid using `autofocus`',
      'The `autofocus` attribute can cause accessibility issues, as it can cause the focus to move around unexpectedly for screen reader users.'],
    ['a11y', 'a11y-distracting-elements', ':is(blink, marquee)', null, 'Distracting elements should not be used',
      'Elements that can be visually distracting like `<marquee>` or `<blink>` can cause accessibility issues for visually impaired users and should be avoided.'],
    ['a11y', 'a11y-hidden', '[aria-hidden]:is(h1, h2, h3, h4, h5, h6)', null,
      'Certain DOM elements are useful for screen reader navigation and should not be hidden', (el) => `${tagOf(el)} element should not be hidden.`],
    ['a11y', 'a11y-img-redundant-alt', 'img[alt]:not([aria-hidden])', (el) => /\\b(?:image|picture|photo)\\b/i.test(el.alt),
      'Redundant text in alt attribute',
      'Screen readers already announce `img` elements as an image. There is no need to use words such as \\\"image\\\", \\\"photo\\\", and/or \\\"picture\\\".'],
    ['a11y', 'a11y-incorrect-aria-attribute-type', '[aria-hidden]', (el) => !['true', 'false'].includes(el.getAttribute('aria-hidden')),
      'Incorrect value for ARIA attribute.', '`aria-hidden` should only receive a boolean.'],
    ['a11y', 'a11y-invalid-href', 'a[href]:is([href=\\\"\\\"], [href=\\\"#\\\"], [href^=\\\"javascript:\\\" i])', null,
      'Invalid `href` attribute', '`href` should not be empty, `\\'#\\'`, or `javascript:`.'],
    ['a11y', 'a11y-invalid-label', 'label',
      (el) => (!el.hasAttribute('for') && !el.querySelector('button, input, meter, output, progress, select, textarea'))
        || (blank(textOf(el)) && !el.querySelector('img[alt]:not([alt=\"\"]), [aria-label]')),   // chezstro-1a6
      '`label` element should have an associated control and a text content.',
      'The `label` element must be associated with a control either by using the `for` attribute or by containing a nested form element. Additionally, the `label` element must have text content.'],
    ['a11y', 'a11y-media-has-caption', 'video:not([muted])', (el) => ![...el.querySelectorAll('track')].some((t) => t.getAttribute('kind') === 'captions'),
      'Unmuted video elements should have captions',
      'Videos without captions can be difficult for deaf and hard-of-hearing users to follow along with. If the video does not need captions, add the `muted` attribute.'],
    ['a11y', 'a11y-misplaced-scope', ':not(th)[scope]', null, 'The `scope` attribute should only be used on `<th>` elements',
      'The `scope` attribute tells the browser and screen readers how to navigate tables. In HTML5, it should only be used on `<th>` elements.'],
    // as Astro reads it, but one name is enough for area and object
    ['a11y', 'a11y-missing-attribute', 'a, area, html, iframe, img, object', (el) => {
      const want = A11Y_REQUIRED[tagOf(el)];
      const missing = ['area', 'object'].includes(tagOf(el)) ? (want.some((a) => el.hasAttribute(a)) ? [] : want) : want.filter((a) => !el.hasAttribute(a));
      return missing.length && `${tagOf(el)} element is missing required attributes for accessibility: ${missing.join(', ')}`;
    }, 'Required attributes missing.', null,
      'Some HTML elements require additional attributes for accessibility. For example, an `img` element requires an `alt` attribute, this attribute is used to describe the content of the image for screen readers.'],
    ['a11y', 'a11y-missing-content', 'a, h1, h2, h3, h4, h5, h6', (el) => {
      if (hiddenByDetails(el) || getComputedStyle(el).visibility !== 'visible' || el.closest('[aria-hidden=\\\"true\\\"]')) return false;
      if (!blank(textOf(el)) || !blank(el.getAttribute('aria-label')) || labelledText(el)) return false;
      if ([...el.querySelectorAll('img')].some((i) => !blank(i.getAttribute('alt')))) return false;
      if ([...el.querySelectorAll('[aria-label]')].some((i) => !blank(i.getAttribute('aria-label')))) return false;   // chezstro-1a6: an icon's name
      if ([...el.querySelectorAll('svg title')].some((t) => !blank(t.textContent))) return false;
      return ![...el.querySelectorAll('input')].some((i) => (i.type === 'image' && !blank(i.getAttribute('alt')))
        || !blank(i.getAttribute('aria-label')) || labelledText(i) || !blank(i.getAttribute('title')));
    }, 'Missing content',
      'Headings and anchors must have an accessible name, which can come from: inner text, aria-label, aria-labelledby, an img with alt property, or an svg with a tag <title></title>.'],
    ['a11y', 'a11y-no-redundant-roles', '[role]:is(' + Object.keys(IMPLICIT).join(', ') + ', input)', (el) => {
      const role = el.getAttribute('role');
      if (!role) return false;
      if ((['ul', 'ol'].includes(tagOf(el)) && role === 'list') || (tagOf(el) === 'li' && role === 'listitem')) return false;
      return role === implicitRole(el);
    }, 'HTML element has redundant ARIA roles', 'Giving these elements an ARIA role that is already set by the browser has no effect and is redundant.'],
    ['a11y', 'a11y-no-interactive-element-to-noninteractive-role', '[role]:is(' + INTERACTIVE.join(', ') + ')', (el) => {
      const role = el.getAttribute('role');
      return isInteractive(el) && role && ARIA_ROLES.includes(role) && NON_INTERACTIVE_ROLES.includes(role);
    }, 'Non-interactive ARIA role used on interactive HTML element.',
      'Interactive HTML elements like `<a>` and `<button>` cannot use non-interactive roles like `heading`, `list`, `menu`, and `toolbar`.'],
    ['a11y', 'a11y-no-noninteractive-element-to-interactive-role', '[role]:not(' + INTERACTIVE.join(', ') + ', div, span)', (el) => {
      const role = el.getAttribute('role');
      return isInteractive(el) && role && ARIA_ROLES.includes(role) && !(ROLE_EXCEPTIONS[tagOf(el)] || []).includes(role)
        && !NON_INTERACTIVE_ROLES.includes(role) && role !== implicitRole(el);   // chezstro-1a6: its own role is just redundant
    }, 'Interactive ARIA role used on non-interactive HTML element.',
      'Interactive roles should not be used to convert a non-interactive element to an interactive element'],
    ['a11y', 'a11y-no-noninteractive-tabindex', '[tabindex]:not([role=\\\"tabpanel\\\"])', (el) => {
      if (el.scrollHeight > el.clientHeight || el.scrollWidth > el.clientWidth || tagOf(el) === 'pre' || !isInteractive(el)) return false;
      if (parseInt(el.getAttribute('tabindex'), 10) < 0) return false;   // chezstro-1a6: focusable from script only, as advised
      return !INTERACTIVE.includes(tagOf(el)) && !['div', 'span'].includes(tagOf(el)) && `${tagOf(el)} elements should not have \\`tabindex\\` attribute`;
    }, 'Invalid `tabindex` on non-interactive element', null,
      'The `tabindex` attribute should only be used on interactive elements, as it can be confusing for keyboard-only users to navigate through non-interactive elements. If your element is only conditionally interactive, consider using `tabindex=\\\"-1\\\"` to make it focusable only when it is actually interactive.'],
    ['a11y', 'a11y-positive-tabindex', '[tabindex]:not([tabindex=\\\"-1\\\"]):not([tabindex=\\\"0\\\"])', null, 'Avoid positive `tabindex` property values',
      'This will move elements out of the expected tab order, creating a confusing experience for keyboard users.'],
    ['a11y', 'a11y-role-has-required-aria-props', '[role]', (el) => {
      const roles = el.getAttribute('role').trim().split(/\\s+/);
      if (roles[0] === implicitRole(el)) return false;   // the element gives them
      const missing = roles.flatMap((r) => (ROLE_REQUIRED[r] || []).filter((a) => !el.hasAttribute(a) && !native(el, a)));
      return missing.length && `${tagOf(el)} element is missing required attributes for its role (${roles.join(' ')}): ${missing.join(', ')}`;
    }, 'Missing attributes required for ARIA role', null],
    ['a11y', 'a11y-structure', 'figcaption:not(figure > figcaption)', null, 'Invalid DOM structure',
      'The DOM structure must be valid for accessibility of the page, for example `figcaption` must be a direct child of `figure`.'],
    ['a11y', 'a11y-unknown-aria-attribute', '*', (el) => {
      const bad = [...el.attributes].filter((a) => a.name.startsWith('aria-') && !ARIA_ATTRIBUTES.includes(a.name.slice(5))).map((a) => a.name);
      return bad.length && `ARIA attributes prefixed with \\`aria-\\` must be valid, non-abstract ARIA attributes: ${bad.join(', ')} isn't one.`;
    }, 'Unknown ARIA attribute', null],
    ['a11y', 'a11y-unknown-role', '[role]', (el) => { const r = el.getAttribute('role'); return !r || !ARIA_ROLES.includes(r); },
      'Unknown ARIA role', 'ARIA roles must be valid, non-abstract ARIA roles.'],
    // chezstro's own
    ['a11y', 'chezstro-button-name', 'button', (el) => blank(el.textContent) && !el.getAttribute('aria-label') && !labelledText(el)
      && !el.getAttribute('title') && !el.querySelector('img[alt]:not([alt=\\\"\\\"]), [aria-label], svg title'),
      'Button with no name', 'A button needs text, `aria-label`, `aria-labelledby`, `title`, or an image or svg with a name inside, so screen readers can say what it does.'],
    ['a11y', 'chezstro-field-label', 'input, select, textarea', (el) => {
      if (['hidden', 'submit', 'button', 'reset', 'image'].includes(el.type)) return false;
      return !((el.id && document.querySelector('label[for=\\\"' + CSS.escape(el.id) + '\\\"]')) || el.closest('label')
        || el.getAttribute('aria-label') || el.getAttribute('aria-labelledby'));
    }, 'Form field without a label', 'Give it a `<label for>`, wrap it in a `<label>`, or give it `aria-label`.'],
    ['a11y', 'chezstro-image-button-alt', 'input[type=\\\"image\\\"]', (el) => blank(el.getAttribute('alt')),
      'Image button without alt text', 'An `<input type=\\\"image\\\">` needs `alt`: it is the button\\'s name.'],
    ['a11y', 'chezstro-title', 'html', () => blank(document.title), 'The page has no `<title>`',
      'The title names the tab and is the first thing a screen reader says on a new page.'],
    ['a11y', 'chezstro-heading-order', 'h2, h3, h4, h5, h6', (el) => {
      const all = [...document.querySelectorAll('h1, h2, h3, h4, h5, h6')];
      const prev = all[all.indexOf(el) - 1];
      return prev && Number(el.tagName[1]) > Number(prev.tagName[1]) + 1 && `The heading jumps from ${tagOf(prev)} to ${tagOf(el)}.`;
    }, 'Heading level skipped', null, 'Screen reader users move through a page by its headings: skipping a level makes it look like something is missing.'],
    ['a11y', 'chezstro-one-h1', 'h1', (el) => document.querySelector('h1') !== el, 'More than one `h1`',
      'One `h1` names the page; use `h2` and below for its sections.'],
    // performance
    ['perf', 'perf-use-image-component', 'img:not([data-image-component])', (el) => {
      const src = el.getAttribute('src');
      if (!src || src.startsWith('data:') || external(src) || el.closest('chez-island') || !el.complete) return false;
      const n = bytesOf(el);
      return n >= 20480 && `This image is ${kb(n)}: put it in \\`src/assets/\\` and use the \\`Image\\` component, which resizes it, converts it to a modern format and sets its size.`;
    }, 'Use the Image component', null],
    ['perf', 'perf-use-loading-lazy', 'img:not([loading]), img[loading=\\\"eager\\\"], iframe:not([loading]), iframe[loading=\\\"eager\\\"]',
      (el) => yOf(el) >= innerHeight && !(el.getAttribute('src') || '').startsWith('data:'),
      'Unoptimized loading attribute', (el) => `This ${el.nodeName} tag is below the fold and could be lazy-loaded to improve performance.`],
    ['perf', 'perf-use-loading-eager', 'img[loading=\\\"lazy\\\"], iframe[loading=\\\"lazy\\\"]',
      (el) => yOf(el) <= innerHeight && !(el.getAttribute('src') || '').startsWith('data:'),
      'Unoptimized loading attribute', (el) => `This ${el.nodeName} tag is above the fold and could be eagerly-loaded to improve performance.`
        + (el.hasAttribute('data-image-component') ? ' Give the `Image` `(loading \"eager\")`.' : '')],
    ['perf', 'perf-use-videos', 'img[src$=\\\".gif\\\" i]', (el) => {
      if (external(el.getAttribute('src')) || !el.complete) return false;
      const n = bytesOf(el);
      return n >= 102400 && `This GIF is ${kb(n)}: a video would be much smaller.`;
    }, 'Use videos instead of GIFs for large animations', null],
    ['perf', 'perf-slow-component-server-render', 'chez-island[server-render-time]', (el) => {
      const ms = parseFloat(el.getAttribute('server-render-time'));
      return ms > 500 && `This island took ${ms} ms to render on the server. It might be doing too much work there, or something is blocking it.`;
    }, 'Island took a long time to render on the server', null],
    ['perf', 'perf-slow-component-client-hydration', 'chez-island[client-render-time]', (el) => {
      const ms = parseFloat(el.getAttribute('client-render-time'));
      return ms > 500 && `This island took ${ms} ms to load and hydrate. Something might be blocking the main thread, or its code is large.`;
    }, 'Island took a long time to hydrate', null],
  ];
  // rules about elements that never show
  const UNSEEN = ['a11y-aria-attributes', 'chezstro-title'];

  // display:contents (an island) shows if what's in it does
  const seen = (el) => el.getClientRects().length > 0
    || (getComputedStyle(el).display === 'contents' && [...el.children].some(seen))
    // chezstro-1a6: an <area> shows where its map's image does
    || (tagOf(el) === 'area' && [...document.querySelectorAll('img[usemap]')]
      .some((i) => i.getAttribute('usemap') === '#' + el.closest('map')?.name && seen(i)));
  function audit() {
    const out = [];
    for (const [cat, code, selector, match, title, message, description] of RULES) {
      for (const el of document.querySelectorAll(selector)) {
        if (host.contains(el) || el.closest('chezstro-dev-toolbar')) continue;
        // hidden things aren't audited, but <html> and <head>'s are what they are
        if (!UNSEEN.includes(code) && el !== document.documentElement && !seen(el)) continue;
        let hit;
        try { hit = match ? match(el) : true; } catch (err) { console.error(`[chezstro] audit rule ${code} failed`, err); continue; }
        if (!hit) continue;
        const msg = typeof hit === 'string' ? hit : typeof message === 'function' ? message(el) : message;
        out.push({ el, cat, code, title, msg, desc: description || '' });
      }
    }
    return out;
  }

  function clearOutlines() {
    outlines.splice(0).forEach((o) => o.remove());
  }
  // chezstro-ydf: an island is display:contents, with no box of its own:
  // it's where its contents are (a client-only one may have none yet)
  function boxOf(el) {
    if (el.getClientRects().length) return el.getBoundingClientRect();
    const range = document.createRange();
    range.selectNodeContents(el);
    return range.getBoundingClientRect();
  }
  function outline(el, label, color) {
    const r = boxOf(el);   // chezstro-ydf
    const o = document.createElement('div');
    o.setAttribute('aria-hidden', 'true');
    Object.assign(o.style, {
      position: 'absolute', zIndex: 2147483645, pointerEvents: 'none',
      left: r.left + scrollX - 2 + 'px', top: r.top + scrollY - 2 + 'px',
      width: Math.max(r.width, 8) + 4 + 'px', height: Math.max(r.height, 8) + 4 + 'px',
      outline: '2px dashed ' + color, borderRadius: '4px',
    });
    const tag = document.createElement('span');
    tag.textContent = label;
    Object.assign(tag.style, { position: 'absolute', top: '-1.6em', left: 0, background: color, color: '#1d1a16',
      font: '11px/1.4 ui-sans-serif, system-ui, sans-serif', padding: '1px 6px', borderRadius: '3px', whiteSpace: 'nowrap' });
    o.appendChild(tag);
    document.body.appendChild(o);
    outlines.push(o);
  }

  function goTo(el) {
    const r = boxOf(el);   // chezstro-ydf: scrollIntoView can't move to a box-less island
    scrollTo({ top: scrollY + r.top + r.height / 2 - innerHeight / 2, left: scrollX + r.left + r.width / 2 - innerWidth / 2, behavior: 'smooth' });
    clearOutlines();
    setTimeout(() => outline(el, describe(el), '#ff8a65'), 350);
  }

  function render() {
    clearOutlines();
    bar.querySelectorAll('[data-tab]').forEach((b) => b.setAttribute('aria-pressed', String(b.dataset.tab === open)));
    // chezstro-ui2.9
    for (const [tab, app] of apps) {
      const on = open === tab;
      app.canvas.classList.toggle('hidden', !on);
      if (on !== app.on) {
        app.on = on;
        app.listeners.forEach((cb) => { try { cb({ state: on }); } catch (err) { console.error(err); } });
      }
    }
    if (open && apps.has(open)) { panel.classList.add('hidden'); return; }
    if (!open) { panel.classList.add('hidden'); return; }
    panel.classList.remove('hidden');
    if (open === 'islands') {
      const list = islands();
      list.forEach((el) => {
        const server = el.tagName === 'CHEZ-SERVER-ISLAND';
        outline(el, (server ? 'server island ' : 'island ') + (el.getAttribute(server ? 'data-component' : 'component') || '?')
          + (server ? '' : ' · client:' + (el.getAttribute('client') || 'load')), server ? '#8fd0ff' : '#ffd166');
      });
      panel.innerHTML = '<h2>Islands</h2>' + (list.length
        ? '<ul>' + list.map((el, i) => {
            const server = el.tagName === 'CHEZ-SERVER-ISLAND';
            return `<li><button data-i=\"${i}\">${esc(el.getAttribute(server ? 'data-component' : 'component') || '?')}</button>
              ${server ? 'server island (still loading)' : 'client:' + esc(el.getAttribute('client') || 'load')}${el.getAttribute('framework') ? ' · ' + esc(el.getAttribute('framework')) : ''}</li>`;
          }).join('') + '</ul>'
        : '<p>No islands on this page. Server islands that already loaded have been replaced by their HTML.</p>');
      panel.querySelectorAll('[data-i]').forEach((b) => b.addEventListener('click', () => goTo(list[Number(b.dataset.i)])));
    } else if (open === 'audit') {
      // chezstro-wy2: by category, each finding outlined on the page
      const found = audit();
      found.forEach((f) => outline(f.el, f.code, f.cat === 'perf' ? '#8fd0ff' : '#ffd166'));
      const md = (s) => esc(s).replace(/`([^`]+)`/g, '<code>$1</code>');
      const cats = [['a11y', 'Accessibility'], ['perf', 'Performance']];
      panel.innerHTML = '<h2>Audit ' + cats.map(([c, name]) => {
          const n = found.filter((f) => f.cat === c).length;
          return `<span class=\"badge${n ? '' : ' ok'}\" title=\"${name}\">${name} ${n}</span>`;
        }).join(' ') + '</h2>'
        + (found.length
          ? cats.map(([c, name]) => {
              const list = found.map((f, i) => [f, i]).filter(([f]) => f.cat === c);
              return list.length ? `<h3>${name}</h3><ul>` + list.map(([f, i]) => `<li class=\"finding\">
                  <div><strong>${md(f.title)}</strong> <button data-i=\"${i}\">${esc(describe(f.el))}</button></div>
                  <p>${md(f.msg)}</p>${f.desc ? `<p class=\"desc\">${md(f.desc)}</p>` : ''}<p class=\"code\">${esc(f.code)}</p></li>`).join('') + '</ul>' : '';
            }).join('')
          : '<p>No accessibility or performance issues detected. These checks are a start, not a full accessibility review.</p>');
      panel.querySelectorAll('[data-i]').forEach((b) => b.addEventListener('click', () => goTo(found[Number(b.dataset.i)].el)));
    } else {
      const info = window.__chezstroDev || {};
      panel.innerHTML = `<h2>This page</h2><dl>
        <dt>Source</dt><dd><code>${esc(info.file || 'unknown')}</code></dd>
        <dt>Rendered</dt><dd>${info.onDemand ? 'on demand, per request' : 'at build time'}</dd>
        <dt>URL</dt><dd><code>${esc(location.pathname)}</code></dd>
        <dt>Base</dt><dd><code>${esc(info.base || '/')}</code></dd>
        </dl><p>Hide the toolbar with ×; bring it back by running <code>chezstroToolbar()</code> in the console, or turn it off with <code>(dev-toolbar . #f)</code> in the config.</p>`;
    }
  }

  // chezstro-wy2: an image's size is known once it loads
  document.addEventListener('load', (e) => {
    if (!host.isConnected || !(e.target instanceof HTMLImageElement)) return;
    clearTimeout(counts.t); counts.t = setTimeout(counts, 300);
  }, true);
  // server islands load after the count: count again when the page changes
  new MutationObserver(() => { if (!host.isConnected) return; clearTimeout(counts.t); counts.t = setTimeout(counts, 300); })
    // chezstro-1a6: and when an island hydrates (its timing is an attribute)
    .observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['hydrated', 'client-render-time'] });
  function counts() {
    root.querySelector('[data-n=islands]').textContent = islands().length;
    root.querySelector('[data-n=audit]').textContent = audit().length;
  }

  bar.addEventListener('click', (e) => {
    const b = e.target.closest('button');
    if (!b) return;
    if (b.hasAttribute('data-hide')) { localStorage.setItem(KEY, '1'); open = null; render(); host.remove(); return; }
    open = open === b.dataset.tab ? null : b.dataset.tab;
    render();
    if (open) (apps.has(open) ? apps.get(open).canvas : panel).focus();   // chezstro-ui2.9
  });
  document.addEventListener('keydown', (e) => { if (e.key === 'Escape' && open) { open = null; render(); } });
  addEventListener('resize', () => { if (open === 'islands' || open === 'audit') render(); });   // chezstro-wy2

  function mount() {
    if (!document.body.contains(host)) document.body.appendChild(host);
    counts();
    startApps();   // chezstro-ui2.9
  }
  window.chezstroToolbar = () => { localStorage.removeItem(KEY); mount(); };
  const start = () => { if (!localStorage.getItem(KEY)) mount(); };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start); else start();
  // the client router swaps the body: put the toolbar back
  document.addEventListener('chezstro:page-load', () => { open = null; render(); start(); });
})();
")
  )
