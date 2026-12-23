'use client';

import { useState } from 'react';
import { inputCls } from '@/components/ui';
import { COMMITTEE_GROUPS, filterStaff, type CommitteeStaff } from '@/lib/course-committee';

/** منتقي لجنة اختبار الدورة (spec/119): من أي مركز، وأسماء خارجية بلا حساب */
export function CommitteePicker({ staff, members, onMembers, external, onExternal }: {
  staff: CommitteeStaff[];
  members: string[];
  onMembers: (ids: string[]) => void;
  external: string;
  onExternal: (text: string) => void;
}) {
  const [q, setQ] = useState('');
  const shown = filterStaff(staff, q, members);
  return (
    <fieldset className="space-y-2">
      <legend className="text-sm font-medium text-ink">لجنة الاختبار ({members.length})</legend>
      <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="ابحث بالاسم أو المركز" aria-label="بحث في أعضاء اللجنة" className={inputCls} />
      <div className="max-h-60 space-y-2 overflow-y-auto rounded-lg border border-line p-2 text-sm">
        {([1, 2, 3] as const).map((g) => {
          const list = shown.filter((s) => s.group === g);
          return list.length ? (
            <div key={g}>
              <div className="text-xs font-bold text-gold-700">{COMMITTEE_GROUPS[g]}</div>
              <div className="grid gap-x-3 sm:grid-cols-2">
                {list.map((s) => (
                  <label key={s.user_id} className="flex items-center gap-2 py-0.5">
                    <input type="checkbox" checked={members.includes(s.user_id)} onChange={(e) => onMembers(e.target.checked ? [...members, s.user_id] : members.filter((x) => x !== s.user_id))} />
                    <span className="font-medium text-navy">{s.name}</span>
                    {g === 3 && s.centers ? <span className="text-xs text-ink-muted">{s.centers}</span> : null}
                  </label>
                ))}
              </div>
            </div>
          ) : null;
        })}
        {shown.length ? null : <p className="text-ink-muted">لا نتائج.</p>}
      </div>
      <label className="block text-sm">
        <span className="font-medium text-ink">أعضاء بلا حساب في النظام (اسم في كل سطر)</span>
        <textarea value={external} onChange={(e) => onExternal(e.target.value)} rows={2} className={`${inputCls} mt-1`} />
      </label>
      <p className="text-xs text-ink-muted">يرصد الدرجات أي عضو له حساب. ومن لا حساب له يُكتب اسمه في كشف الدورة، ويرصد عنه المعلم.</p>
    </fieldset>
  );
}
