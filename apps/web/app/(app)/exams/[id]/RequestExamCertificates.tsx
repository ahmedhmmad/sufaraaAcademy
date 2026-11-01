'use client';

import { useState } from 'react';
import { btnPrimary, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** طلب شهادات الناجحين من صفحة الاختبار (D93): تذهب إلى موافقة الإدارة */
export function RequestExamCertificates({ examId, students }: { examId: string; students: { id: string; name: string }[] }) {
  const { busy, error, done, ready, run } = useAction();
  const [picked, setPicked] = useState(students.map((s) => s.id));
  return (
    <div className="space-y-3">
      <ul className="grid gap-2 text-sm sm:grid-cols-2">
        {students.map((s) => (
          <li key={s.id}>
            <label className="flex items-center gap-2">
              <input type="checkbox" checked={picked.includes(s.id)} onChange={() => setPicked(picked.includes(s.id) ? picked.filter((x) => x !== s.id) : [...picked, s.id])} />
              {s.name}
            </label>
          </li>
        ))}
      </ul>
      <button
        type="button"
        className={btnPrimary}
        disabled={busy || !ready || !picked.length}
        onClick={() => run(() => rpc('request_exam_certificates', { p_exam: examId, p_students: picked }), { success: 'أُرسلت الطلبات إلى موافقة الإدارة' })}
      >
        طلب الشهادات ({picked.length})
      </button>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}
