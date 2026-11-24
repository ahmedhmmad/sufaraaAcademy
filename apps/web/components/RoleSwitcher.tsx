'use client';
import { useTransition } from 'react';
import { setActiveRole } from '@/app/(app)/active-role-action';

/** مبدِّل الدور (spec/67 ر-ج): لمن له أكثر من دور؛ يغيّر القائمة والرئيسية لا الصلاحيات */
export function RoleSwitcher({ options, active }: { options: { key: string; label: string }[]; active: string }) {
  const [pending, start] = useTransition();
  if (options.length < 2) return null;
  return (
    <label className="block rounded-xl bg-white/10 p-2.5 text-white">
      <span className="mb-1 block text-[11px] font-bold text-gold-300">أنت الآن بصفة</span>
      <select
        value={active}
        disabled={pending}
        onChange={(e) => start(() => setActiveRole(e.target.value))}
        className="w-full rounded-lg border border-white/20 bg-navy-900 px-2 py-1.5 text-sm font-bold text-white"
        aria-label="تبديل الدور"
      >
        {options.map((o) => (
          <option key={o.key} value={o.key}>{o.label}</option>
        ))}
      </select>
    </label>
  );
}
