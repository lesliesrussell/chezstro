#!chezscheme
;; chezstro-jvb
;; Client-side JavaScript shipped by chezstro. Pages get no JS by default;
;; the island runtime is only linked from pages that render an island.
(library (chezstro runtime)
  (export islands-runtime-js livereload-js)
  (import (chezscheme))

  ;; <chez-island component="X" client="load|idle|visible|media|only" props="{...}">
  ;; hydrates by importing ../_islands/X.js (relative to this script, so it
  ;; works under any base path) and calling its default export (el, props).
  (define islands-runtime-js "// chezstro island runtime
const style = document.createElement('style');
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
      io.observe(this.firstElementChild || this);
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
    const name = this.getAttribute('component');
    const props = JSON.parse(this.getAttribute('props') || '{}');
    try {
      const mod = await import(new URL(`../_islands/${name}.js`, import.meta.url));
      await mod.default(this, props);
      this.setAttribute('hydrated', '');
    } catch (err) {
      console.error(`[chezstro] island ${name} failed to hydrate`, err);
    }
  }
}
if (!customElements.get('chez-island')) customElements.define('chez-island', ChezIsland);
")

  ;; Dev-only: poll the dev server for a new build id and reload.
  (define livereload-js "// chezstro dev live reload
(() => {
  let current = null;
  async function poll() {
    try {
      const res = await fetch('/__chezstro/build-id', { cache: 'no-store' });
      const id = await res.text();
      if (current === null) current = id;
      else if (id !== current) return location.reload();
    } catch (_) { /* server restarting */ }
    setTimeout(poll, 700);
  }
  poll();
})();
")
  )
