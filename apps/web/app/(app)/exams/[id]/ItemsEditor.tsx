'use client';

import { useState } from 'react';
import { btnGhost, btnPrimary, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { itemsError, itemsPayload, SUGGESTED_ITEMS, type ExamItemDraft, type ExamItemsMode } from '@/lib/course-exam-items';
import { useAction } from '@/lib/use-action';
import { ExamItemsPicker } from '../ExamItemsPicker';

/** تعديل درجة اختبار الدورة وبنودها قبل بدء الرصد (spec/120) */
export function ItemsEditor({ examId, version, current }: { examId: string; version: number; current: { label: string; max: number }[] }) {
  const { busy, error, ready, run } = useAction();
  const [open, setOpen] = useState(false);
  const [mode, setMode] = useState<ExamItemsMode>(current.length > 1 ? 'items' : 'full');
  const [items, setItems] = useState<ExamItemDraft[]>(current.length > 1 ? current.map((i) => ({ label: i.label, max: String(i.max) })) : SUGGESTED_ITEMS);
  if (!open) return <button type="button" className={btnGhost} disabled={!ready} onClick={() => setOpen(true)}>تعديل درجات البنود</button>;
  return (
    <div className="w-full space-y-3">
      <ExamItemsPicker mode={mode} onMode={setMode} items={items} onItems={setItems} />
      <div className="flex flex-wrap items-center gap-2">
        <button
          type="button"
          className={btnPrimary}
          disabled={busy || !ready || (mode === 'items' && !!itemsError(items))}
          onClick={() => run(() => rpc('set_course_exam_items', { p_exam: examId, p_expected_version: version, p_items: itemsPayload(mode, items) }), { onOk: () => setOpen(false) })}
        >
          حفظ الدرجات العظمى
        </button>
        <button type="button" className={btnGhost} onClick={() => setOpen(false)}>إغلاق</button>
        {error ? <Notice kind="error">{error}</Notice> : null}
      </div>
    </div>
  );
}
