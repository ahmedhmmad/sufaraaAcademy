import type { ReactNode } from 'react';

export const iso = (d: Date) => d.toISOString().slice(0, 10);
export const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

/** الفترة المطلوبة (آخر 30 يوماً افتراضياً، وحدها الأقصى 92 يوماً) */
export function rangeOf(sp: { from?: string; to?: string }): { from: string; to: string } {
  const to = sp.to && DATE_RE.test(sp.to) ? sp.to : iso(new Date());
  let from = sp.from && DATE_RE.test(sp.from) ? sp.from : iso(new Date(Date.parse(to) - 29 * 86_400_000));
  if (from > to) from = to;
  const min = iso(new Date(Date.parse(to) - 92 * 86_400_000));
  return { from: from < min ? min : from, to };
}

export function Kpi({ label, value, hint, tone = 'text-primary-container' }: { label: string; value: ReactNode; hint?: string; tone?: string }) {
  return (
    <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
      <div className="text-sm font-bold text-ink-muted">{label}</div>
      <div className={`mt-1 text-3xl font-extrabold tabular-nums ${tone}`}>{value}</div>
      {hint ? <div className="mt-1 text-xs text-ink-muted">{hint}</div> : null}
    </div>
  );
}

export const pct = (n: number, d: number) => (d > 0 ? Math.round((n / d) * 100) : null);
export const pctLabel = (n: number, d: number) => {
  const v = pct(n, d);
  return v === null ? '—' : `${v}%`;
};
export const rateTone = (v: number | null): 'green' | 'gold' | 'red' | 'gray' => (v === null ? 'gray' : v >= 90 ? 'green' : v >= 75 ? 'gold' : 'red');

export interface DayRow {
  date: string;
  due: boolean;
  status: 'present' | 'absent' | 'excused' | 'not_due' | 'pending' | 'unrecorded';
  source: string | null;
  derived_absence: boolean;
}

export const STATUS_AR: Record<DayRow['status'], { label: string; tone: 'green' | 'red' | 'gold' | 'gray' | 'navy' }> = {
  present: { label: 'حاضر', tone: 'green' },
  absent: { label: 'غائب', tone: 'red' },
  excused: { label: 'معذور (تصحيح إداري)', tone: 'gold' },
  not_due: { label: 'ليس يوم عمل', tone: 'gray' },
  pending: { label: 'لم يُسجَّل بعد', tone: 'navy' },
  unrecorded: { label: 'بلا تسجيل (لم يُحسم)', tone: 'gold' },
};
