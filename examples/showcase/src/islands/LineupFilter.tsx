// chezstro-i45
// React, rendered on the server and hydrated when it scrolls into view.
// Filter the lineup by day, or search by name and genre.
import { useId, useMemo, useState } from 'react';
import { matches } from './lib/match.ts';

type Act = { slug: string; name: string; genre: string; origin: string; day: string; stage: string; href: string; art: string; headliner: boolean };

const DAYS = ['all', 'friday', 'saturday', 'sunday'] as const;

export default function LineupFilter({ acts }: { acts: Act[] }) {
  const [day, setDay] = useState<(typeof DAYS)[number]>('all');
  const [query, setQuery] = useState('');
  const searchId = useId();
  const shown = useMemo(
    () => acts.filter((a) => (day === 'all' || a.day === day) && matches(query, a.name, a.genre, a.origin)),
    [acts, day, query],
  );

  return (
    <div>
      <div className="flex flex-wrap items-center gap-3">
        <div role="group" aria-label="Day" className="flex flex-wrap gap-2">
          {DAYS.map((d) => (
            <button
              key={d}
              type="button"
              aria-pressed={day === d}
              onClick={() => setDay(d)}
              className={'rounded-full px-4 py-2 text-sm font-bold uppercase tracking-wider ' + (day === d ? 'bg-lime text-ink' : 'bg-white/10 hover:bg-white/20')}
            >
              {d}
            </button>
          ))}
        </div>
        <label htmlFor={searchId} className="sr-only">Search the lineup</label>
        <input
          id={searchId}
          type="search"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          placeholder="Search acts, genres, cities…"
          className="ml-auto w-full rounded-full border border-white/20 bg-night px-5 py-2 md:w-72"
        />
      </div>
      <p className="mt-4 text-sm text-white/60" aria-live="polite">
        {shown.length} of {acts.length} acts
      </p>
      <ul className="mt-6 grid grid-cols-2 gap-5 md:grid-cols-4">
        {shown.map((a) => (
          <li key={a.slug}>
            <a href={a.href} className="group block overflow-hidden rounded-2xl border border-white/10 bg-night hover:border-hot">
              <img src={a.art} alt="" width={600} height={600} loading="lazy" decoding="async" className="aspect-square w-full object-cover transition-transform duration-500 group-hover:scale-105" />
              <div className="p-4">
                {a.headliner && <span className="chip">Headliner</span>}
                <h3 className="display mt-2 text-2xl md:text-3xl">{a.name}</h3>
                <p className="mt-1 text-sm capitalize text-white/65">{a.day} · {a.stage}</p>
              </div>
            </a>
          </li>
        ))}
      </ul>
      {shown.length === 0 && <p className="mt-8 text-lg">Nobody matches “{query}”. Try “rock”.</p>}
    </div>
  );
}
