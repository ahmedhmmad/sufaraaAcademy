'use client';

import { Badge, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** الأدوار العامة التي تُمنح لموظف من صفحته (D111). رئيس قسم التحفيظ ومدير الدورات أولاً لأنهما الأكثر استعمالاً */
const ROLES: { code: string; label: string; hint: string }[] = [
  { code: 'hifz_supervisor', label: 'رئيس قسم التحفيظ', hint: 'كل حلقات التحفيظ في كل المراكز' },
  { code: 'courses_supervisor', label: 'مدير قسم الدورات', hint: 'كل الدورات في كل المراكز' },
  { code: 'academy_director', label: 'مدير الأكاديمية', hint: 'الإدارة العليا: كل الأكاديمية (D155)' },
  { code: 'general_supervisor', label: 'المشرف العام', hint: 'كل الأكاديمية' },
  { code: 'secretary', label: 'السكرتير', hint: 'كل الأكاديمية' },
  { code: 'accountant', label: 'المحاسب', hint: 'المالية' },
  { code: 'admin', label: 'مدير النظام', hint: 'كل صلاحيات النظام، وهو غير مدير الأكاديمية' },
];

/** منح الدور العام وسحبه (الفرض والرتبة في قاعدة البيانات: set_global_role) */
export function GlobalRoles({ userId, roles, titles = {} }: { userId: string; roles: string[]; titles?: Record<string, string> }) {
  const { busy, error, ready, run } = useAction();
  const has = new Set(roles);
  return (
    <div className="space-y-2">
      <p className="text-xs text-ink-muted">يُجمع الدور العام مع عمله في المركز (معلماً أو مشرف مركز). يُسجَّل من منح ومتى.</p>
      <ul className="divide-y divide-line-soft">
        {ROLES.map((r) => {
          const on = has.has(r.code);
          return (
            <li key={r.code} className="flex items-center justify-between gap-3 py-2">
              <div className="min-w-0">
                <div className="text-sm font-bold text-primary-container">
                  {titles[r.code] ?? r.label} {on ? <Badge tone="gold">ممنوح</Badge> : null}
                </div>
                <div className="text-xs text-ink-muted">{r.hint}</div>
              </div>
              <button
                type="button"
                disabled={busy || !ready}
                onClick={() => run(() => rpc('set_global_role', { p_user: userId, p_role: r.code, p_grant: !on }), { success: on ? `سُحب دور ${titles[r.code] ?? r.label}` : `مُنح دور ${titles[r.code] ?? r.label}` })}
                className={`shrink-0 rounded-xl border-[1.5px] px-3 py-1.5 text-xs font-bold transition disabled:opacity-60 ${
                  on ? 'border-bad-bd bg-white text-bad-fg hover:bg-bad-bg' : 'border-primary-container bg-white text-primary-container hover:bg-navy-50'
                }`}
              >
                {on ? 'سحب' : 'منح'}
              </button>
            </li>
          );
        })}
      </ul>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
