import type { ReactNode } from 'react';

// مكونات واجهة مشتركة بهوية الأكاديمية (كحلي وذهبي، خط Cairo، وزخرفة المحراب). بلا حالة: صالحة للخادم والعميل.

export const inputCls =
  'w-full rounded-xl border border-navy-100 bg-white px-3.5 py-2.5 text-sm text-slate-900 shadow-sm placeholder:text-slate-400 transition focus:border-gold focus:outline-none focus:ring-2 focus:ring-gold/30 disabled:bg-slate-100 disabled:text-slate-500';
export const btnPrimary =
  'inline-flex items-center justify-center gap-2 rounded-xl bg-navy px-5 py-2.5 text-sm font-bold text-white shadow-sm transition hover:bg-navy-700 hover:shadow-md focus-visible:ring-2 focus-visible:ring-gold disabled:cursor-not-allowed disabled:opacity-60';
export const btnGold =
  'inline-flex items-center justify-center gap-2 rounded-xl bg-gold-gradient px-5 py-2.5 text-sm font-bold text-navy-900 shadow-sm transition hover:brightness-105 hover:shadow-md disabled:cursor-not-allowed disabled:opacity-60';
export const btnGhost =
  'inline-flex items-center justify-center gap-2 rounded-xl border border-navy-100 bg-white px-3.5 py-2 text-sm font-semibold text-navy-700 transition hover:border-gold hover:bg-gold-50 disabled:cursor-not-allowed disabled:opacity-60';
export const btnDanger =
  'inline-flex items-center justify-center gap-2 rounded-xl border border-red-200 bg-white px-3.5 py-2 text-sm font-semibold text-red-700 transition hover:bg-red-50 disabled:cursor-not-allowed disabled:opacity-60';

export function PageHeader({ title, subtitle, actions }: { title: string; subtitle?: string; actions?: ReactNode }) {
  return (
    <div className="mb-6 flex flex-wrap items-end justify-between gap-3">
      <div className="min-w-0">
        <h1 className="font-display text-3xl font-bold leading-tight text-navy sm:text-4xl">{title}</h1>
        <div className="mt-1.5 h-1 w-14 rounded-full bg-gold-gradient" aria-hidden="true" />
        {subtitle ? <p className="mt-2 text-sm text-slate-600">{subtitle}</p> : null}
      </div>
      {actions ? <div className="flex flex-wrap items-center gap-2">{actions}</div> : null}
    </div>
  );
}

export function Card({ title, children, className = '', accent = false }: { title?: string; children: ReactNode; className?: string; accent?: boolean }) {
  return (
    <section className={`rounded-2xl border border-navy-100/70 bg-white p-4 shadow-card sm:p-5 ${accent ? 'accent-top' : ''} ${className}`}>
      {title ? <h2 className="mb-3 text-base font-extrabold text-navy">{title}</h2> : null}
      {children}
    </section>
  );
}

const TONES = {
  gray: 'bg-slate-100 text-slate-700 ring-slate-200',
  green: 'bg-emerald-50 text-emerald-800 ring-emerald-200',
  gold: 'bg-gold-100 text-gold-700 ring-gold-200',
  red: 'bg-red-50 text-red-800 ring-red-200',
  navy: 'bg-navy text-white ring-navy-700',
} as const;

export function Badge({ tone = 'gray', children }: { tone?: keyof typeof TONES; children: ReactNode }) {
  return <span className={`inline-block whitespace-nowrap rounded-full px-2.5 py-0.5 text-xs font-bold ring-1 ring-inset ${TONES[tone]}`}>{children}</span>;
}

export function Notice({ kind = 'info', children }: { kind?: 'info' | 'error' | 'success'; children: ReactNode }) {
  const cls = {
    info: 'bg-gold-50 text-navy-800 border-gold-200',
    error: 'bg-red-50 text-red-800 border-red-200',
    success: 'bg-emerald-50 text-emerald-800 border-emerald-200',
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
      <label htmlFor={htmlFor} className="mb-1.5 block text-sm font-bold text-navy-700">
        {label}
      </label>
      {children}
      {hint ? <p className="mt-1 text-xs text-slate-500">{hint}</p> : null}
    </div>
  );
}

export function Empty({ children }: { children: ReactNode }) {
  return <p className="rounded-xl border border-dashed border-navy-200 bg-navy-50/40 px-4 py-8 text-center text-sm text-slate-500">{children}</p>;
}

/** جدول بتمرير أفقي على الجوال */
export function Table({ head, children }: { head: string[]; children: ReactNode }) {
  return (
    <div className="overflow-x-auto rounded-xl border border-navy-100/80">
      <table className="w-full min-w-[32rem] border-collapse text-sm">
        <thead className="bg-navy-50 text-navy-700">
          <tr>
            {head.map((h) => (
              <th key={h} className="whitespace-nowrap px-3 py-2.5 text-right text-xs font-extrabold">
                {h}
              </th>
            ))}
          </tr>
        </thead>
        <tbody className="divide-y divide-navy-50 [&>tr:hover]:bg-gold-50/40">{children}</tbody>
      </table>
    </div>
  );
}

export const td = 'px-3 py-2.5 align-middle';
