// chezstro-i45
// A dev toolbar app: in `chezstro dev`, the ⚡ button opens this panel.
import { bars } from './bars.js';

export default {
  async init(canvas, app) {
    canvas.innerHTML = '<h2>Festival</h2><p>Counting…</p>';
    const stats = await (await fetch('/__festival')).json();
    canvas.innerHTML = `
      <h2>SLAMBANG at a glance</h2>
      <p><strong>${stats.acts}</strong> acts, <strong>${stats.drafts}</strong> of them drafts (visible in dev only)</p>
      ${bars(stats.sets)}
      <p><small>From the festival integration's dev-request hook.</small></p>`;
    if (stats.drafts > 0) app.toggleNotification({ state: true, level: 'warning' });
    app.onToggled(({ state }) => { if (state) app.toggleNotification({ state: false }); });
    document.addEventListener('chezstro:page-load', () => console.log('[festival] now on', location.pathname));
  },
};
