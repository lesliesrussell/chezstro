// chezstro-i45
// Case- and accent-insensitive search over a few fields.
const fold = (s: string) => s.normalize('NFD').replace(/\p{Diacritic}/gu, '').toLowerCase();

export function matches(query: string, ...fields: string[]): boolean {
  const q = fold(query.trim());
  return q === '' || fields.some((f) => fold(f).includes(q));
}
