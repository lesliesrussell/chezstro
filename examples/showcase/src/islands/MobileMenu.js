// chezstro-i45
// Loaded only on narrow screens (client "media"): folds the nav behind a button.
export default function menu(el) {
  const button = el.querySelector('button');
  const nav = document.getElementById('site-nav');
  if (!button || !nav) return;
  nav.classList.add('collapsible');
  button.hidden = false;
  const set = (open) => {
    nav.classList.toggle('open', open);
    button.setAttribute('aria-expanded', String(open));
  };
  button.addEventListener('click', () => set(!nav.classList.contains('open')));
  // closes on Escape (back to the button), a click outside, or a link;
  // the document listeners go when the client router swaps the page
  const gone = new AbortController();
  document.addEventListener('chezstro:before-navigate', () => gone.abort(), { once: true });
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && nav.classList.contains('open')) { set(false); button.focus(); }
  }, { signal: gone.signal });
  document.addEventListener('click', (e) => {
    if (!nav.contains(e.target) && !button.contains(e.target)) set(false);
  }, { signal: gone.signal });
  nav.addEventListener('click', (e) => { if (e.target.closest('a')) set(false); });
}
