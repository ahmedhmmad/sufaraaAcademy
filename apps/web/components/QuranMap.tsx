// خريطة المصحف الشريف (D161، spec/66 ب-4): لكل جزء حالته؛ المؤكَّد إتمامه، والمحفوظ قبل الالتحاق (بلون مستقل أو كالمؤكَّد بخيار
// الإعدادات quran_map.previous_style)، والجزء الحالي، ونسبة ما سُجّل منه بالآيات (الحفظ الجديد والقديم من نطاقاته)، والمتبقي.
export interface QuranMapData {
  direction: 'asc' | 'desc';
  previous_style: 'distinct' | 'confirmed';
  previous: number[];
  juz: { juz: number; covered: number; total: number; percent: number }[];
}

export function QuranMap({ done, current, map }: { done: Set<number>; current: number; map: QuranMapData | null }) {
  const previous = new Set(map?.previous ?? []);
  const asConfirmed = map?.previous_style === 'confirmed';
  const percent = new Map((map?.juz ?? []).map((x) => [x.juz, x.percent]));
  return (
    <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
      <div className="mb-3 flex flex-wrap gap-4 text-xs text-ink-muted">
        <span className="inline-flex items-center gap-1"><span className="h-3 w-3 rounded bg-navy" />مؤكَّد</span>
        {previous.size && !asConfirmed ? <span className="inline-flex items-center gap-1"><span className="h-3 w-3 rounded border-2 border-navy bg-navy-50" />محفوظ سابقاً</span> : null}
        <span className="inline-flex items-center gap-1"><span className="h-3 w-3 rounded bg-gold-gradient" />قيد الحفظ</span>
        <span className="inline-flex items-center gap-1"><span className="h-3 w-3 rounded border border-line bg-navy-50" />متبقٍّ</span>
      </div>
      <div className="grid grid-cols-5 gap-2 sm:grid-cols-10">
        {Array.from({ length: 30 }, (_, i) => i + 1).map((j) => {
          const isDone = done.has(j) || (asConfirmed && previous.has(j));
          const isPrev = !isDone && previous.has(j);
          const isCurrent = j === current && !isDone && !isPrev;
          const pct = percent.get(j) ?? 0;
          const cls = isDone
            ? 'bg-navy text-gold-300'
            : isPrev
              ? 'border-2 border-navy bg-navy-50 text-navy'
              : isCurrent
                ? 'bg-gold-gradient text-navy-900 ring-2 ring-gold/40'
                : 'border border-line bg-navy-50 text-ink-muted';
          const label = isDone ? 'مؤكَّد' : isPrev ? 'سابقاً' : isCurrent ? 'الحالي' : pct > 0 ? `${pct}%` : 'جزء';
          return (
            <div key={j} className={`relative flex aspect-square flex-col items-center justify-center overflow-hidden rounded-xl text-center ${cls}`} title={`الجزء ${j}${pct ? ` · سُجّل ${pct}% منه بالآيات` : ''}`}>
              <span className="text-lg font-extrabold tabular-nums leading-none">{j}</span>
              <span className="mt-0.5 text-[10px] font-bold">{label}</span>
              {pct > 0 && !isDone && !isPrev ? (
                <span className="absolute inset-x-1.5 bottom-1.5 h-1 overflow-hidden rounded-full bg-white/60" aria-hidden="true">
                  <span className="block h-full rounded-full bg-gold" style={{ width: `${Math.min(100, pct)}%` }} />
                </span>
              ) : null}
            </div>
          );
        })}
      </div>
    </div>
  );
}
