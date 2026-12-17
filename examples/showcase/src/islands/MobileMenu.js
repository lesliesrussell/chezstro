// chezstro-i45
// Loaded only on narrow screens (client "media"): folds the nav behind a button.
export default function menu(el) {
  const button = el.querySelector('button');
  const nav = document.getElementById('site-nav');
  if (!button || !nav) return;
  nav.classList.add('collapsible');
  button.hidden = false;
  button.addEventListener('click', () => {
    const open = nav.classList.toggle('open');
    button.setAttribute('aria-expanded', String(open));
  });
}
