// chezstro-i45
// Solid, rendered on the server and hydrated when visible. It listens to
// /api/pulse, a server-sent event stream (a streamed on-demand endpoint),
// and moves the crowd-energy bars as readings arrive.
import { createSignal, For, onCleanup, onMount } from 'solid-js';
import Bar from './ui/Bar.jsx';

type Reading = { stage: string; energy: number };

export default function LiveMeter(props: { stages: Reading[]; feed: string }) {
  const [levels, setLevels] = createSignal(props.stages);
  const [status, setStatus] = createSignal('waiting for the feed…');
  onMount(() => {
    const source = new EventSource(props.feed);
    source.addEventListener('energy', (e) => {
      const r: Reading = JSON.parse((e as MessageEvent).data);
      setLevels((all) => all.map((s) => (s.stage === r.stage ? r : s)));
      setStatus('live');
    });
    source.onerror = () => setStatus('reconnecting…');
    onCleanup(() => source.close());
    // the client router swaps pages without unmounting islands: close then too
    document.addEventListener('chezstro:before-navigate', () => source.close(), { once: true });
  });
  return (
    <div class="card p-6">
      <div class="flex items-baseline justify-between">
        <h3 class="display text-3xl">Crowd energy</h3>
        <span class="chip">{status()}</span>
      </div>
      <div class="mt-6 grid gap-4">
        <For each={levels()}>{(r) => <Bar label={r.stage} value={r.energy} />}</For>
      </div>
    </div>
  );
}
