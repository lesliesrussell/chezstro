<!-- chezstro-i45 -->
<!-- Svelte 5, rendered on the server and hydrated at load. Star the sets you
     want; clashes light up, and your picks stay in localStorage. -->
<script>
  let { sets, days } = $props();
  const uid = $props.id();
  let picked = $state([]);
  let day = $state(days[0]);

  $effect(() => {
    // a damaged saved value starts over rather than breaking the planner
    try {
      const saved = JSON.parse(localStorage.getItem('slambang:planner') ?? '[]');
      if (Array.isArray(saved)) picked = saved.filter((id) => sets.some((s) => s.id === id));
    } catch {}
  });

  function toggle(id) {
    picked = picked.includes(id) ? picked.filter((p) => p !== id) : [...picked, id];
    localStorage.setItem('slambang:planner', JSON.stringify(picked));
  }

  // arrow keys move between the day tabs, as tabs do
  function tabKey(e, i) {
    const step = { ArrowRight: 1, ArrowLeft: -1, Home: -i, End: days.length - 1 - i }[e.key];
    if (step === undefined) return;
    e.preventDefault();
    const next = (i + step + days.length) % days.length;
    day = days[next];
    document.getElementById(`${uid}-${days[next]}`)?.focus();
  }

  const mins = (t) => { const [h, m] = t.split(':').map(Number); return h * 60 + m; };
  const clashes = $derived(
    new Set(
      sets.filter((a) => picked.includes(a.id) && sets.some((b) =>
        b.id !== a.id && picked.includes(b.id) && a.day === b.day &&
        mins(a.start) < mins(b.end) && mins(b.start) < mins(a.end))).map((s) => s.id)));
  const today = $derived(sets.filter((s) => s.day === day).sort((a, b) => mins(a.start) - mins(b.start)));
</script>

<div class="planner">
  <div class="tabs" role="tablist" aria-label="Day">
    {#each days as d, i}
      <button type="button" role="tab" id="{uid}-{d}" aria-selected={day === d} aria-controls="{uid}-panel"
              tabindex={day === d ? 0 : -1} onclick={() => (day = d)} onkeydown={(e) => tabKey(e, i)}>{d}</button>
    {/each}
  </div>
  <ol role="tabpanel" id="{uid}-panel" aria-labelledby="{uid}-{day}">
    {#each today as s (s.id)}
      <li class:picked={picked.includes(s.id)} class:clash={clashes.has(s.id)}>
        <time>{s.start}–{s.end}</time>
        <a href={s.href}>{s.artist}</a>
        <span class="stage">{s.stage}</span>
        <button type="button" aria-pressed={picked.includes(s.id)} aria-label="Star {s.artist}" onclick={() => toggle(s.id)}>
          {picked.includes(s.id) ? '★' : '☆'}
        </button>
      </li>
    {/each}
  </ol>
  <p class="summary" aria-live="polite">
    {picked.length} starred{#if clashes.size}{' · '}<strong>{clashes.size} clash</strong>, you'll need to run{/if}
  </p>
</div>

<style>
  .tabs { display: flex; gap: .5rem; margin-bottom: 1.25rem; }
  .tabs button { padding: .5rem 1.1rem; border-radius: 999px; background: #ffffff14; font-weight: 700; text-transform: uppercase; letter-spacing: .08em; }
  .tabs button[aria-selected='true'] { background: var(--color-ice); color: var(--color-ink); }
  ol { display: grid; gap: .6rem; }
  li { display: grid; grid-template-columns: 7rem 1fr auto auto; align-items: center; gap: 1rem; padding: .9rem 1.1rem; border-radius: 1rem; background: var(--color-night); border: 1px solid #ffffff14; }
  li.picked { border-color: var(--color-lime); }
  li.clash { border-color: var(--color-hot); background: #ff2e9718; }
  time { font-variant-numeric: tabular-nums; color: var(--color-lime); font-weight: 700; }
  a { font-family: var(--font-display); font-size: 1.6rem; text-transform: uppercase; text-decoration: none; }
  a:hover { color: var(--color-hot); }
  .stage { font-size: .75rem; text-transform: uppercase; letter-spacing: .1em; opacity: .6; }
  @media (max-width: 600px) {
    li { grid-template-columns: 5.2rem 1fr auto; gap: .6rem; padding: .8rem; }
    .stage { display: none; }
    a { font-size: 1.25rem; }
  }
  li button { font-size: 1.6rem; line-height: 1; color: var(--color-lime); }
  .summary { margin-top: 1rem; color: #ffffffaa; }
  .summary strong { color: var(--color-hot); }
</style>
