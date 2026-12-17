// chezstro-i45
// A Solid child component. It lives in a subfolder, so it's a helper bundled
// into LiveMeter, not an island of its own.
export default function Bar(props) {
  return (
    <div>
      <div class="flex justify-between text-sm font-bold uppercase tracking-widest">
        <span>{props.label}</span>
        <span class="tabular-nums text-lime">{props.value}%</span>
      </div>
      <meter class="energy mt-1 h-4 w-full" aria-label={`${props.label} energy`} min="0" max="100" low="35" high="80" optimum="100" value={props.value} />
    </div>
  );
}
