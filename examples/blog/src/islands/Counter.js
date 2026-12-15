// chezstro-jvb
// Island: hydrates the server-rendered Counter markup.
export default function hydrate(el, { start = 0 }) {
  let count = start;
  const out = el.querySelector('output');
  el.querySelectorAll('button[data-step]').forEach((button) => {
    button.addEventListener('click', () => {
      count += Number(button.dataset.step);
      out.textContent = count;
    });
  });
}
