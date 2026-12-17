// chezstro-i45
// The site's one page script: bundled by esbuild with an npm package
// (canvas-confetti) and a module from src/lib/. It runs once per document;
// chezstro:page-load fires after every client-router navigation too.
import confetti from 'canvas-confetti';
import { onEveryPage, $$ } from '../lib/dom.ts';

const palette = ['#ff2e97', '#c4ff2e', '#2ee6ff', '#ffc83d'];
// on the page's thread: a worker would come from a blob: URL, which the CSP refuses
const fire = confetti.create(undefined, { resize: true, useWorker: false });

function boom(origin = { x: 0.5, y: 0.4 }) {
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  fire({ particleCount: 140, spread: 80, origin, colors: palette, disableForReducedMotion: true });
}

onEveryPage(() => {
  // a ticket was just bought: the page says so with data-celebrate
  if (document.querySelector('[data-celebrate]')) boom();
  for (const el of $$('[data-confetti]')) {
    el.addEventListener('click', (e) => {
      const r = (e.currentTarget as HTMLElement).getBoundingClientRect();
      boom({ x: (r.left + r.width / 2) / innerWidth, y: (r.top + r.height / 2) / innerHeight });
    });
  }
});
