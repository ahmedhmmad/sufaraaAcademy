'use client';

// تعطيل برامج في مقارنات لوحة الأوائل (D185 (9)): لكل مقارنة مربع لكل برنامج؛ المؤشَّر يُحتسب، وغير المؤشَّر لا يدخلها.
import { useState } from 'react';
import { btnPrimary, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { CATEGORIES, type ProgramsOff } from '@/lib/leaderboard';
import { useAction } from '@/lib/use-action';

export function ProgramsForm({ programs, initial }: { programs: { code: string; name: string }[]; initial: ProgramsOff }) {
  const [off, setOff] = useState<ProgramsOff>(initial);
  const { busy, error, done, ready, run } = useAction();
  const toggle = (k: (typeof CATEGORIES)[number]['key'], code: string, on: boolean) =>
    setOff((o) => {
      const cur = new Set(o[k] ?? []);
      if (on) cur.delete(code);
      else cur.add(code);
      return { ...o, [k]: [...cur] };
    });
  return (
    <div className="space-y-3">
      <div className="overflow-x-auto">
        <table className="w-full min-w-[36rem] border border-navy text-sm">
          <thead>
            <tr className="bg-gold text-navy">
              <th className="px-3 py-2 text-start font-bold">المقارنة</th>
              {programs.map((p) => <th key={p.code} className="px-3 py-2 text-center font-bold">{p.name}</th>)}
            </tr>
          </thead>
          <tbody>
            {CATEGORIES.map((c, i) => (
              <tr key={c.key} className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
                <td className="px-3 py-2 font-bold text-navy">{c.title}</td>
                {programs.map((p) => {
                  const on = !(off[c.key] ?? []).includes(p.code);
                  return (
                    <td key={p.code} className="px-3 py-2 text-center">
                      <input
                        type="checkbox"
                        className="h-4 w-4 accent-gold"
                        aria-label={`${c.title}: ${p.name}`}
                        checked={on}
                        onChange={(e) => toggle(c.key, p.code, e.target.checked)}
                      />
                    </td>
                  );
                })}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => run(() => rpc('set_leaderboard_programs', { p_off: off }), { success: 'حُفظ الإعداد' })}>
        {busy ? 'جارٍ الحفظ…' : 'حفظ'}
      </button>
      {done ? <Notice kind="success">{done}</Notice> : null}
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
