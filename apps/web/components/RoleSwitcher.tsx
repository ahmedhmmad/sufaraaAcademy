'use client';
import { useTransition } from 'react';
import { setActiveRole } from '@/app/(app)/active-role-action';

/** مبدِّل الدور (spec/67 ر-ج، D167) في الشريط العلوي لمن له أكثر من دور: يغيّر الواجهة والنطاق المعروض لا الصلاحيات */
export function RoleSwitcher({ options, active }: { options: { key: string; label: string }[]; active: string }) {
  const [pending, start] = useTransition();
  if (options.length < 2) return null;
  return (
    <label className="inline-flex h-10 shrink-0 items-center gap-2 rounded-xl border-[1.5px] border-gold bg-gold-50 ps-3 pe-1.5 text-sm font-bold text-navy shadow-sm">
      <span className="hidden sm:inline">أنت الآن:</span>
      <select
        value={active}
        disabled={pending}
        onChange={(e) => start(() => setActiveRole(e.target.value))}
        className="h-8 max-w-[11rem] rounded-lg border-0 bg-navy px-2 text-sm font-bold text-white focus:outline-none focus:ring-2 focus:ring-gold"
        aria-label="تبديل الدور"
      >
        {options.map((o) => (
          <option key={o.key} value={o.key}>{o.label}</option>
        ))}
      </select>
    </label>
  );
}
