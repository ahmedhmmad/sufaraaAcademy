// خريطة المصحف الشريف (D161، spec/66 ب-4): لكل جزء حالته من مصادرها كلها:
// المؤكَّد إتمامه، والمحفوظ سابقاً (المصرَّح به عند الالتحاق، وما قبل أبكر موضع معروف في اتجاه الطالب)، والجزء الحالي
// (جزء موضعه التالي)، ونسبة كل جزء: «من السجل السابق» (التقارير المستوردة) و«مسجَّل في النظام» بلونين،
// وخيار الإعدادات quran_map.previous_style = confirmed يوحّد الألوان (السابق كالمؤكَّد، والمستورد كالمسجَّل).
export interface QuranMapData {
  direction: 'asc' | 'desc';
  previous_style: 'distinct' | 'confirmed';
  previous: number[];
  current?: number | null;
  juz: { juz: number; covered: number; total: number; percent: number; recorded?: number; imported?: number; recorded_percent?: number }[];
}

export function QuranMap({ done, current, map }: { done: Set<number>; current: number; map: QuranMapData | null }) {
  const previous = new Set(map?.previous ?? []);
  const unified = map?.previous_style === 'confirmed';
  const byJuz = new Map((map?.juz ?? []).map((x) => [x.juz, x]));
  const cur = map?.current ?? current;
  const anyImported = !unified && (map?.juz ?? []).some((x) => (x.imported ?? 0) > 0);
  return (
    <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
      <div className="mb-3 flex flex-wrap gap-4 text-xs text-ink-muted">
        <span className="inline-flex items-center gap-1"><span className="h-3 w-3 rounded bg-navy" />مؤكَّد</span>
        {previous.size && !unified ? <span className="inline-flex items-center gap-1"><span className="h-3 w-3 rounded border-2 border-navy bg-navy-50" />محفوظ سابقاً</span> : null}
        <span className="inline-flex items-center gap-1"><span className="h-3 w-3 rounded bg-gold-gradient" />قيد الحفظ</span>
        <span className="inline-flex items-center gap-1"><span className="h-1.5 w-4 rounded-full bg-gold" />مسجَّل في النظام</span>
        {anyImported ? <span className="inline-flex items-center gap-1"><span className="h-1.5 w-4 rounded-full bg-navy" />من السجل السابق</span> : null}
        <span className="inline-flex items-center gap-1"><span className="h-3 w-3 rounded border border-line bg-navy-50" />متبقٍّ</span>
      </div>
      <div className="grid grid-cols-5 gap-2 sm:grid-cols-10">
        {Array.from({ length: 30 }, (_, i) => i + 1).map((j) => {
          const isDone = done.has(j) || (unified && previous.has(j));
          const isPrev = !isDone && previous.has(j);
          const isCurrent = j === cur && !isDone && !isPrev;
          const x = byJuz.get(j);
          const pct = x?.percent ?? 0;
          // المسجَّل ذهبي، والمستورد كحلي بعده (أو الكل ذهبي إن وُحّدت الألوان)
          const recPct = unified ? pct : (x?.recorded_percent ?? pct);
          const impPct = unified ? 0 : Math.max(0, pct - recPct);
          const cls = isDone
            ? 'bg-navy text-gold-300'
            : isPrev
              ? 'border-2 border-navy bg-navy-50 text-navy'
              : isCurrent
                ? 'bg-gold-gradient text-navy-900 ring-2 ring-gold/40'
                : 'border border-line bg-navy-50 text-ink-muted';
          const label = isDone ? 'مؤكَّد' : isPrev ? 'سابقاً' : isCurrent ? 'الحالي' : pct > 0 ? `${pct}%` : 'جزء';
          return (
            <div
              key={j}
              className={`relative flex aspect-square flex-col items-center justify-center overflow-hidden rounded-xl text-center ${cls}`}
              title={`الجزء ${j}${pct ? ` · ${pct}%${impPct ? ` (من السجل السابق ${impPct}%)` : ''}` : ''}`}
            >
              <span className="text-lg font-extrabold tabular-nums leading-none">{j}</span>
              <span className="mt-0.5 text-[10px] font-bold">{label}</span>
              {pct > 0 && !isDone && !isPrev ? (
                <span className="absolute inset-x-1.5 bottom-1.5 flex h-1 overflow-hidden rounded-full bg-white/60" aria-hidden="true">
                  <span className="block h-full bg-gold" style={{ width: `${Math.min(100, recPct)}%` }} />
                  <span className="block h-full bg-navy" style={{ width: `${Math.min(100, impPct)}%` }} />
                </span>
              ) : null}
            </div>
          );
        })}
      </div>
    </div>
  );
}
