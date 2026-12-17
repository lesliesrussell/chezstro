// chezstro-i45
// Browser-only (client "only"): a canvas of bouncing equalizer bars. Its
// children, a still fallback, show until it starts.
export default function visualizer(el, { bars = 48 }) {
  const canvas = document.createElement('canvas');
  canvas.setAttribute('aria-hidden', 'true');
  canvas.className = 'block h-full w-full';
  el.replaceChildren(canvas);
  const ctx = canvas.getContext('2d');
  const colors = ['#ff2e97', '#c4ff2e', '#2ee6ff', '#ffc83d'];
  const still = matchMedia('(prefers-reduced-motion: reduce)').matches;
  let frame = 0;
  const draw = () => {
    const w = (canvas.width = canvas.clientWidth * devicePixelRatio);
    const h = (canvas.height = canvas.clientHeight * devicePixelRatio);
    ctx.clearRect(0, 0, w, h);
    const bw = w / bars;
    for (let i = 0; i < bars; i++) {
      const level = 0.15 + 0.85 * Math.abs(Math.sin(i * 0.42 + frame * 0.045) * Math.cos(i * 0.13 - frame * 0.02));
      ctx.fillStyle = colors[i % colors.length];
      ctx.fillRect(i * bw + 2, h - level * h, bw - 4, level * h);
    }
    frame++;
    if (!still && el.isConnected) requestAnimationFrame(draw);
  };
  draw();
}
