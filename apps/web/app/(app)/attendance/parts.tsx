import Link from 'next/link';
import { MonthSelect } from '@/components/MonthSelect';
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

// ---- كشف شهري ----
export interface MonthInfo {
  key: string; // YYYY-MM
  first: string; // YYYY-MM-01
  prev: string;
  next: string;
  label: string;
}

const addMonth = (key: string, n: number) => {
  const [y, m] = key.split('-').map(Number) as [number, number];
  const d = new Date(Date.UTC(y, m - 1 + n, 1));
  return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}`;
};

export function monthOf(m?: string): MonthInfo {
  const cur = iso(new Date()).slice(0, 7);
  const key = m && /^\d{4}-(0[1-9]|1[0-2])$/.test(m) && m <= cur ? m : cur;
  return {
    key,
    first: `${key}-01`,
    prev: addMonth(key, -1),
    next: addMonth(key, 1) <= cur ? addMonth(key, 1) : '',
    label: new Date(`${key}-01T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' }),
  };
}

/** كل أيام الشهر (من 1 حتى آخر يوم) كنصوص YYYY-MM-DD. الأيام المستقبلية بلا خلية، فلا تُحتسب */
export function daysOfMonth(month: MonthInfo): string[] {
  const out: string[] = [];
  const [y, m] = month.key.split('-').map(Number) as [number, number];
  const last = new Date(Date.UTC(y, m, 0)).getUTCDate();
  for (let d = 1; d <= last; d += 1) out.push(`${month.key}-${String(d).padStart(2, '0')}`);
  return out;
}

export const WEEKDAY_AR = ['أحد', 'اثنين', 'ثلاثاء', 'أربعاء', 'خميس', 'جمعة', 'سبت'];
export const weekdayOf = (date: string) => WEEKDAY_AR[new Date(`${date}T00:00:00Z`).getUTCDay()]!;

export function MonthBar({ month, base, keep }: { month: MonthInfo; base: string; keep: Record<string, string> }) {
  const href = (key: string) => `${base}?${new URLSearchParams({ ...keep, m: key }).toString()}`;
  const arrow = 'inline-flex h-10 w-10 items-center justify-center rounded-xl border border-line text-lg font-bold text-primary-container hover:bg-navy-50';
  return (
    <div className="flex flex-wrap items-center gap-2">
      <Link href={href(month.prev)} className={arrow} aria-label="الشهر السابق">
        ›
      </Link>
      <form method="get" action={base} className="flex items-center gap-2">
        {Object.entries(keep).map(([k, v]) => (
          <input key={k} type="hidden" name={k} value={v} />
        ))}
        <MonthSelect name="m" defaultValue={month.key} max={iso(new Date()).slice(0, 7)} className="h-10 rounded-xl border border-line bg-white px-3 text-sm font-bold text-primary-container" />
        <button type="submit" className="h-10 rounded-xl bg-navy-50 px-4 text-sm font-bold text-primary-container hover:bg-navy-50/70">
          عرض
        </button>
      </form>
      {month.next ? (
        <Link href={href(month.next)} className={arrow} aria-label="الشهر التالي">
          ‹
        </Link>
      ) : (
        <span className={`${arrow} opacity-30`} aria-hidden="true">
          ‹
        </span>
      )}
      <span className="ms-2 text-lg font-extrabold text-primary-container">{month.label}</span>
    </div>
  );
}

const CELL: Record<string, { ch: string; cls: string; title: string }> = {
  present: { ch: '✓', cls: 'bg-ok-bg text-ok-fg', title: 'حاضر' },
  late: { ch: 'م', cls: 'bg-warn-bg text-warn-fg', title: 'متأخر' },
  absent: { ch: 'غ', cls: 'bg-bad-bg text-bad-fg', title: 'غائب' },
  excused: { ch: 'ع', cls: 'bg-navy-50 text-primary-container', title: 'معذور' },
  unrecorded: { ch: '؟', cls: 'bg-warn-bg text-warn-fg', title: 'بلا إقرار (لم يُحسم)' },
  pending: { ch: '…', cls: 'bg-navy-50 text-ink-muted', title: 'لم يُسجَّل بعد' },
};

export function Cell({ status }: { status?: string }) {
  const c = status ? CELL[status] : undefined;
  if (!c) return <span className="text-line">·</span>;
  return (
    <span title={c.title} className={`inline-flex h-7 w-7 items-center justify-center rounded-lg text-xs font-extrabold ${c.cls}`}>
      {c.ch}
    </span>
  );
}

export function Legend({ items }: { items: string[] }) {
  return (
    <div className="flex flex-wrap items-center gap-3 text-xs text-ink-muted">
      {items.map((k) => (
        <span key={k} className="inline-flex items-center gap-1.5">
          <Cell status={k} /> {CELL[k]?.title}
        </span>
      ))}
    </div>
  );
}
