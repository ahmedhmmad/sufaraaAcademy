// عناصر صفحات القوائم الموحّدة (إعادة الهيكلة بطلب المالك 2026-11-05): ترويسة القائمة، وشريط التصفية، وجدول محاذى.
import Link from 'next/link';
import type { ReactNode } from 'react';

export function ListHeader({ title, subtitle, action }: { title: string; subtitle: string; action?: ReactNode }) {
  return (
    <div className="flex flex-wrap items-end justify-between gap-3">
      <div>
        <h1 className="text-2xl font-extrabold text-navy">{title}</h1>
        <p className="mt-1 text-sm text-ink-muted">{subtitle}</p>
      </div>
      {action}
    </div>
  );
}

export const primaryLink = 'inline-flex h-11 items-center gap-2 rounded-xl border border-gold/40 bg-gold-gradient px-5 text-sm font-bold text-navy-900 shadow-sm';
export const field = 'h-11 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm';

/** شريط التصفية: حقول GET مع زر «تصفية» ورابط «مسح» */
export function FilterBar({ action, children, clearHref }: { action: string; children: ReactNode; clearHref?: string }) {
  return (
    <form method="get" action={action} className="flex flex-wrap items-end gap-2 rounded-2xl border border-line bg-white p-3 shadow-card">
      {children}
      <button type="submit" className="inline-flex h-11 items-center rounded-xl bg-navy px-5 text-sm font-bold text-white hover:bg-navy-900">
        تصفية
      </button>
      {clearHref ? (
        <Link href={clearHref} className="inline-flex h-11 items-center px-3 text-sm font-bold text-ink-muted hover:text-navy">
          مسح
        </Link>
      ) : null}
    </form>
  );
}

/** جدول برؤوس وخانات بالمحاذاة نفسها (text-start وحشوة واحدة) */
export function DataTable({ head, children, minWidth = '48rem' }: { head: ReactNode[]; children: ReactNode; minWidth?: string }) {
  return (
    <div className="overflow-x-auto rounded-2xl border border-line bg-white shadow-card">
      <table className="w-full text-sm" style={{ minWidth }}>
        <thead className="bg-navy-50 text-navy">
          <tr>
            {head.map((h, i) => (
              <th key={i} className="whitespace-nowrap px-4 py-3 text-start text-xs font-extrabold">{h}</th>
            ))}
          </tr>
        </thead>
        <tbody className="divide-y divide-line">{children}</tbody>
      </table>
    </div>
  );
}

export const cell = 'px-4 py-3 text-start align-middle';
