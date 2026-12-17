// chezstro-i45
// Imported by app.js: the dev server serves the app's own folder.
export function bars(rows) {
  const max = Math.max(...rows.map((r) => r.count), 1);
  return '<ul style="list-style:none;padding:0">' + rows.map((r) =>
    `<li>${r.day}: <span style="display:inline-block;height:.7em;width:${(r.count / max) * 8}em;background:#c4ff2e"></span> ${r.count} sets</li>`).join('') + '</ul>';
}
