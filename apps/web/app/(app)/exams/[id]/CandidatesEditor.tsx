'use client';

import { useState } from 'react';
import { arabicIncludes } from '@/lib/arabic';
import { btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** تعديل المختبَرين قبل الرصد (4F-1): طلاب المركز النشطون، والخادم يفرض الصلاحية والحالة والإصدار */
export function CandidatesEditor({ examId, version, students, selected }: { examId: string; version: number; students: { id: string; name: string }[]; selected: string[] }) {
  const [picked, setPicked] = useState(() => new Set(selected));
  const [q, setQ] = useState('');
  const { busy, error, done, ready, run } = useAction();
  const shown = students.filter((s) => arabicIncludes(s.name, q));
  const toggle = (id: string) =>
    setPicked((p) => {
      const n = new Set(p);
      if (n.has(id)) n.delete(id);
      else n.add(id);
      return n;
    });

  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-3">
        <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="بحث بالاسم" aria-label="بحث بالاسم" className={`${inputCls} w-56`} />
        <span className="text-sm font-bold text-navy">المختارون {picked.size}</span>
      </div>
      <ul className="grid max-h-80 gap-1 overflow-y-auto rounded-xl border border-line p-2 sm:grid-cols-2 lg:grid-cols-3">
        {shown.map((s) => (
          <li key={s.id}>
            <label className="flex cursor-pointer items-center gap-2 rounded-lg px-2 py-1 text-sm hover:bg-navy-50">
              <input type="checkbox" checked={picked.has(s.id)} onChange={() => toggle(s.id)} />
              {s.name}
            </label>
          </li>
        ))}
      </ul>
      <button
        type="button"
        className={btnPrimary}
        disabled={busy || !ready || picked.size === 0}
        onClick={() => run(() => rpc('set_exam_candidates', { p_exam: examId, p_candidates: [...picked], p_expected_version: version }), { success: 'حُفظ المختبَرون' })}
      >
        حفظ المختبَرين
      </button>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}
