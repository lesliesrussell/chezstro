/** @jsxImportSource preact */
// chezstro-i45
// Preact, beside React on the same site (the pragma above picks its JSX).
// Each click calls the `cheer` action on the server, which counts every
// cheer from every visitor.
import { useState } from 'preact/hooks';
import { actions } from '/_chezstro/actions.js';

export default function Applause({ label = 'Cheer' }) {
  const [total, setTotal] = useState(null);
  const [busy, setBusy] = useState(false);
  const [pops, setPops] = useState([]);

  async function cheer() {
    setBusy(true);
    const { data, error } = await actions.cheer({ loudness: 1 + Math.floor(Math.random() * 10) });
    setBusy(false);
    if (error) return setTotal(`(${error.message})`);
    setTotal(data.total);
    setPops((p) => [...p.slice(-5), Date.now()]);
  }

  return (
    <div class="applause card my-6 flex flex-wrap items-center gap-4 p-5">
      <button type="button" class="btn" onClick={cheer} disabled={busy}>
        👏 {label}
      </button>
      <p class="text-lg" aria-live="polite">
        {total === null ? 'Be the first to cheer.' : <span><strong class="text-lime">{total}</strong> cheers so far</span>}
      </p>
      <span aria-hidden="true" class="pops">{pops.map((t) => <span key={t} class="pop">✶</span>)}</span>
    </div>
  );
}
