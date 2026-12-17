// chezstro-i45
// A plain island in TypeScript: the server rendered the numbers (the
// Countdown component); this keeps them ticking.
import { secondsUntil, split } from './lib/time.ts';

export default function countdown(el: HTMLElement, props: { target: string }) {
  const cells = new Map<string, HTMLElement>();
  el.querySelectorAll<HTMLElement>('[data-unit]').forEach((dd) => cells.set(dd.dataset.unit!, dd));
  const tick = () => {
    const parts = split(secondsUntil(props.target));
    for (const [unit, value] of Object.entries(parts)) {
      const cell = cells.get(unit);
      if (cell && cell.textContent !== String(value)) cell.textContent = String(value);
    }
  };
  tick();
  const timer = setInterval(tick, 1000);
  // the client router swaps pages without unloading: stop when we're gone
  document.addEventListener('chezstro:before-navigate', () => clearInterval(timer), { once: true });
}
