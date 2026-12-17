// chezstro-i45
// Vue, with render functions (no .vue compiler needed). Rendered on the
// server, hydrated on idle. Votes go to the `vote` action over plain fetch:
// POST /_actions/vote with JSON.
import { defineComponent, h, onMounted, ref } from 'vue';

export default defineComponent({
  props: { songs: { type: Array, required: true }, base: { type: String, default: '/' } },
  setup(props) {
    const tallies = ref(Object.fromEntries(props.songs.map((s) => [s, 0])));
    const voted = ref([]);
    const error = ref('');
    const post = async (name, input) => {
      const res = await fetch(`${props.base}_actions/${name}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(input),
      });
      const body = await res.json();
      if (!res.ok) throw new Error(body.error?.message ?? 'That didn’t work');
      tallies.value = body.data.tallies;
      voted.value = body.data.voted;
    };
    // the server's counts, and this visitor's votes (kept in the session)
    onMounted(() => post('tallies', {}).catch(() => {}));
    async function vote(song) {
      if (voted.value.includes(song)) return;   // one per song: no need to ask
      error.value = '';
      try { await post('vote', { song }); } catch (e) { error.value = e.message; }
    }
    return () =>
      h('div', { class: 'card p-6' }, [
        h('h3', { class: 'display text-3xl' }, 'Request the encore'),
        h('p', { class: 'mt-1 text-sm text-white/60' }, 'One tap per song. The top pick closes Sunday.'),
        h('ul', { class: 'mt-5 space-y-3' },
          props.songs.map((song) => {
            const total = Object.values(tallies.value).reduce((a, b) => a + b, 0) || 1;
            const share = Math.round((tallies.value[song] / total) * 100);
            return h('li', { key: song }, [
              h('button', {
                type: 'button',
                class: 'flex w-full items-center justify-between rounded-xl px-4 py-3 text-left font-bold ' +
                  (voted.value.includes(song) ? 'bg-hot text-ink' : 'bg-white/10 hover:bg-white/20'),
                'aria-pressed': voted.value.includes(song),
                onClick: () => vote(song),
              }, [h('span', song), h('span', { class: 'tabular-nums' }, `${tallies.value[song]} · ${share}%`)]),
            ]);
          })),
        error.value ? h('p', { class: 'mt-3 text-hot', role: 'alert' }, error.value) : null,
      ]);
  },
});
