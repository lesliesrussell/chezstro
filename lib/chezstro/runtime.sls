#!chezscheme
;; chezstro-jvb
;; Client-side JavaScript shipped by chezstro. Pages get no JS by default;
;; the island runtime is only linked from pages that render an island.
(library (chezstro runtime)
  (export islands-runtime-js livereload-js router-js
          framework-adapters)  ; chezstro-apz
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
      // display:contents has no box: observe the placeholder, or a sentinel
      let target = this.firstElementChild;
      if (!target) { target = document.createElement('span'); target.setAttribute('data-chz-sentinel', ''); this.append(target); }
      io.observe(target);
    } else if (client === 'media') {
      const mq = matchMedia(this.getAttribute('media') || 'all');
      if (mq.matches) run();
      else mq.addEventListener('change', (e) => e.matches && run(), { once: true });
    } else {
      run();
    }
  }
  async hydrate() {
    if (this.hydrated) return;
    this.hydrated = true;
    this.querySelector(':scope > [data-chz-sentinel]')?.remove();
    const name = this.getAttribute('component');
    const props = JSON.parse(this.getAttribute('props') || '{}');
    try {
      const mod = await import(new URL(`../_islands/${name}.js`, import.meta.url));
      const framework = this.getAttribute('framework');
      if (framework) {
        // chezstro-apz: a framework component, mounted by its adapter
        const adapter = await import(new URL(`./frameworks/${framework}.js`, import.meta.url));
        await adapter.default(this, mod.default, props);
      } else {
        await mod.default(this, props);
      }
      this.setAttribute('hydrated', '');
    } catch (err) {
      console.error(`[chezstro] island ${name} failed to hydrate`, err);
    }
  }
}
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
        const [n, full] = id.split(' ');
        const was = current.split(' ')[1];
        current = id;
        // the dev error page comes back on any change, CSS too
        if (full === undefined || full !== was || window.__chzErrorPage) return location.reload();
        swapping = swapping.then(() => hotCss(n)).then(() => console.debug('[chezstro] CSS updated')).catch(() => location.reload());
      }
    } catch (_) { /* server restarting */ }
    setTimeout(poll, 700);
  }
  poll();
})();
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

const eligible = (a) => {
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
  const url = eligible(a);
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
    '(("react" . "import { createElement } from 'react';
import { createRoot } from 'react-dom/client';
export default (el, Component, props) => { el.textContent = ''; createRoot(el).render(createElement(Component, props)); };
")
      ("preact" . "import { h, render } from 'preact';
export default (el, Component, props) => { el.textContent = ''; render(h(Component, props), el); };
")
      ("vue" . "import { createApp } from 'vue';
export default (el, Component, props) => { el.textContent = ''; createApp(Component, props).mount(el); };
")
      ("svelte" . "import { mount } from 'svelte';
export default (el, Component, props) => { el.textContent = ''; mount(Component, { target: el, props }); };
")
      ("solid" . "import { createComponent } from 'solid-js';
import { render } from 'solid-js/web';
export default (el, Component, props) => { el.textContent = ''; render(() => createComponent(Component, props), el); };
")))
  )
