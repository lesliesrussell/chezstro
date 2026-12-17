// chezstro-i45
// A helper module: bundled into the islands that import it, never an island itself.
export function secondsUntil(iso: string): number {
  return Math.max(0, Math.floor((Date.parse(iso) - Date.now()) / 1000));
}

export function split(left: number): Record<'days' | 'hours' | 'min' | 'sec', number> {
  return {
    days: Math.floor(left / 86400),
    hours: Math.floor((left % 86400) / 3600),
    min: Math.floor((left % 3600) / 60),
    sec: left % 60,
  };
}
