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

  function audit() {
    const out = [];
    const add = (el, msg) => { if (el === document.documentElement || el.getClientRects().length) out.push({ el, msg }); };
    // a name from text, aria-label(ledby), title, or an image or svg inside
    const named = (el) => (el.textContent || '').trim() || el.getAttribute('aria-label') || el.getAttribute('aria-labelledby')
      || el.getAttribute('title') || el.querySelector('img[alt]:not([alt=\"\"]), [aria-label], svg title');
    document.querySelectorAll('img').forEach((img) => {
      if (!img.hasAttribute('alt')) add(img, 'image without alt text (use alt=\"\" if it is decorative)');
    });
    document.querySelectorAll('a').forEach((a) => {
      if (!named(a)) add(a, 'link with no text or label');
      if (!a.hasAttribute('href')) add(a, 'link without href');
    });
    document.querySelectorAll('button').forEach((b) => {
      if (!named(b)) add(b, 'button with no text or label');
    });
    document.querySelectorAll('input, select, textarea').forEach((f) => {
      if (['hidden', 'submit', 'button', 'reset'].includes(f.type)) return;
      if (f.type === 'image') { if (!f.getAttribute('alt')) add(f, 'image button without alt text'); return; }
      const labelled = (f.id && document.querySelector('label[for=\"' + CSS.escape(f.id) + '\"]')) || f.closest('label')
        || f.getAttribute('aria-label') || f.getAttribute('aria-labelledby');
      if (!labelled) add(f, 'form field without a label');
    });
    if (!document.documentElement.getAttribute('lang')) add(document.documentElement, '<html> has no lang attribute');
    if (!document.title.trim()) add(document.documentElement, 'the page has no <title>');
    let last = 0;
    document.querySelectorAll('h1, h2, h3, h4, h5, h6').forEach((h) => {
      const level = Number(h.tagName[1]);
      if (last && level > last + 1) add(h, `heading jumps from h${last} to h${level}`);
      last = level;
    });
    if (document.querySelectorAll('h1').length > 1) add(document.querySelectorAll('h1')[1], 'more than one h1');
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
      const found = audit();
      panel.innerHTML = '<h2>Audit</h2>' + (found.length
        ? '<ul>' + found.map((f, i) => `<li><button data-i=\"${i}\">${esc(describe(f.el))}</button>: ${esc(f.msg)}</li>`).join('') + '</ul>'
        : '<p>Nothing found. These checks are a start, not a full accessibility review.</p>');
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

  // server islands load after the count: count again when the page changes
  new MutationObserver(() => { if (!host.isConnected) return; clearTimeout(counts.t); counts.t = setTimeout(counts, 300); })
    .observe(document.documentElement, { childList: true, subtree: true });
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
  addEventListener('resize', () => { if (open === 'islands') render(); });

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
