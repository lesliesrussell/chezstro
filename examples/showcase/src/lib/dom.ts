// chezstro-i45
// Shared by scripts: src/lib/ is never built on its own.
export const $$ = <T extends Element = HTMLElement>(sel: string, root: ParentNode = document) =>
  Array.from(root.querySelectorAll<T>(sel));

// run now, and again whenever the client router swaps in a new page
export function onEveryPage(fn: () => void) {
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', fn, { once: true });
  else fn();
  document.addEventListener('chezstro:page-load', fn);
}
