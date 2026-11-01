import type { ReactNode } from 'react';

// مكونات واجهة مشتركة وفق نظام التصميم (stitch_/…/DESIGN.md): كحلي وذهبي وورق دافئ، وخط Tajawal. بلا حالة: صالحة للخادم والعميل.

export const inputCls =
  'h-11 w-full rounded-xl border-[1.5px] border-line bg-white px-3.5 text-sm text-ink shadow-sm placeholder:text-ink-muted transition focus:border-gold focus:outline-none focus:ring-[3px] focus:ring-gold/20 disabled:bg-slate-100 disabled:text-slate-500';
export const btnPrimary =
  'ui-btn-primary inline-flex h-11 items-center justify-center gap-2 rounded-xl bg-brand px-5 text-sm font-bold text-white shadow-sm transition hover:bg-brand-hover hover:shadow-md focus-visible:ring-2 focus-visible:ring-gold disabled:cursor-not-allowed disabled:opacity-60';
export const btnGold =
  'ui-btn-gold inline-flex h-11 items-center justify-center gap-2 rounded-xl border border-gold/40 bg-gold-gradient px-5 text-sm font-bold text-navy-900 shadow-sm transition hover:brightness-105 hover:shadow-[0_0_0_4px_rgba(201,151,43,0.18)] disabled:cursor-not-allowed disabled:opacity-60';
export const btnGhost =
  'ui-btn-ghost inline-flex h-10 items-center justify-center gap-2 rounded-xl border-[1.5px] border-primary-container bg-transparent px-3.5 text-sm font-bold text-primary-container transition hover:bg-navy-50 disabled:cursor-not-allowed disabled:opacity-60';
export const btnDanger =
  'inline-flex h-10 items-center justify-center gap-2 rounded-xl border-[1.5px] border-bad-bd bg-white px-3.5 text-sm font-bold text-bad-fg transition hover:bg-bad-bg disabled:cursor-not-allowed disabled:opacity-60';

export function PageHeader({ title, subtitle, actions }: { title: string; subtitle?: string; actions?: ReactNode }) {
  return (
    <div className="ui-title mb-6 flex flex-wrap items-end justify-between gap-4">
      <div className="min-w-0">
        <div className="flex items-center gap-3">
          <span className="ui-titlebar h-9 w-1.5 shrink-0 rounded-full bg-gold-gradient" aria-hidden="true" />
          <h1 className="text-2xl font-extrabold leading-tight text-primary-container sm:text-[2rem] sm:leading-[2.75rem]">{title}</h1>
        </div>
        <span className="ui-goldline mt-2 hidden h-[3px] w-[42px] rounded bg-gold-gradient" aria-hidden="true" />
        {subtitle ? <p className="ui-subtitle mt-1 ps-[1.125rem] text-sm text-ink-muted">{subtitle}</p> : null}
      </div>
      {actions ? <div className="flex flex-wrap items-center gap-2">{actions}</div> : null}
    </div>
  );
}

export function Card({ title, children, className = '', accent = false, action }: { title?: string; children: ReactNode; className?: string; accent?: boolean; action?: ReactNode }) {
  return (
    <section className={`ui-card rounded-2xl border border-line bg-white p-5 shadow-card ${accent ? 'accent-top' : ''} ${className}`}>
      {title || action ? (
        <div className="mb-4 flex items-center justify-between gap-3">
          {title ? <h2 className="text-lg font-bold text-primary-container">{title}</h2> : <span />}
          {action}
        </div>
      ) : null}
      {children}
    </section>
  );
}

const TONES = {
  gray: 'bg-slate-100 text-slate-700 border-slate-200',
  green: 'bg-ok-bg text-ok-fg border-ok-bd',
  gold: 'bg-warn-bg text-warn-fg border-warn-bd',
  red: 'bg-bad-bg text-bad-fg border-bad-bd',
  info: 'bg-info-bg text-info-fg border-info-bd',
  navy: 'bg-primary-container text-white border-primary-container',
  amber: 'bg-gold-100 text-gold-700 border-gold-200',
} as const;

/** شارة حالة (pill): ارتفاع 28px، خط 12px بوزن 700 (حاضر/متأخر/غائب/مستأذن وغيرها) */
export function Badge({ tone = 'gray', children }: { tone?: keyof typeof TONES; children: ReactNode }) {
  return <span className={`ui-badge inline-flex h-7 items-center whitespace-nowrap rounded-full border px-3 text-xs font-bold ${TONES[tone]}`}>{children}</span>;
}

export function Notice({ kind = 'info', children }: { kind?: 'info' | 'error' | 'success'; children: ReactNode }) {
  const cls = {
    info: 'bg-gold-50 text-navy-800 border-gold-200',
    error: 'bg-bad-bg text-bad-fg border-bad-bd',
    success: 'bg-ok-bg text-ok-fg border-ok-bd',
  }[kind];
  return (
    <div role={kind === 'error' ? 'alert' : 'status'} className={`rounded-xl border px-3.5 py-2.5 text-sm ${cls}`}>
      {children}
    </div>
  );
}

export function Field({ label, htmlFor, hint, children }: { label: string; htmlFor: string; hint?: string; children: ReactNode }) {
  return (
    <div>
      <label htmlFor={htmlFor} className="mb-2 block text-sm font-bold text-primary-container">
        {label}
      </label>
      {children}
      {hint ? <p className="mt-1 text-xs text-ink-muted">{hint}</p> : null}
    </div>
  );
}

export function Empty({ children }: { children: ReactNode }) {
  return <p className="rounded-xl border border-dashed border-gold/40 bg-gold-50/50 px-4 py-8 text-center text-sm text-ink-muted">{children}</p>;
}

/** مؤشر تقدم: مسار #EEF2FB وتعبئة ذهبية متدرجة تسير من اليمين إلى اليسار */
export function Meter({ value, max = 100, tone = 'gold', label }: { value: number; max?: number; tone?: 'gold' | 'green' | 'navy'; label?: string }) {
  const pct = Math.max(0, Math.min(100, Math.round((value / (max || 1)) * 100)));
  const fill = { gold: 'bg-gold-gradient', green: 'bg-emerald-600', navy: 'bg-primary-container' }[tone];
  return (
    <div className="h-2 overflow-hidden rounded-full bg-navy-50" role="progressbar" aria-valuenow={pct} aria-valuemin={0} aria-valuemax={100} aria-label={label}>
      <div className={`h-full rounded-full ${fill}`} style={{ width: `${pct}%` }} />
    </div>
  );
}

/** جدول بتمرير أفقي على الجوال: رأس #EEF2FB وصفوف بارتفاع سخي (لا تُقصّ الحركات) */
export function Table({ head, children }: { head: ReactNode[]; children: ReactNode }) {
  return (
    <div className="ui-table overflow-x-auto rounded-xl border border-line">
      <table className="w-full min-w-[32rem] border-collapse text-sm">
        <thead className="bg-navy-50 text-primary-container">
          <tr>
            {head.map((h, i) => (
              <th key={i} className="whitespace-nowrap px-4 py-3 text-right text-xs font-bold">
                {h}
              </th>
            ))}
          </tr>
        </thead>
        <tbody className="divide-y divide-line-soft [&>tr:hover]:bg-[#faf8f3]">{children}</tbody>
      </table>
    </div>
  );
}

export const td = 'px-4 py-3.5 align-middle';
