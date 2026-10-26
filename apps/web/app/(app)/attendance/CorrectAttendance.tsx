'use client';

import { useState, type FormEvent } from 'react';
import { btnGhost, btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function CorrectAttendance({ teacherId, centerId, date }: { teacherId: string; centerId: string; date: string }) {
  const [open, setOpen] = useState(false);
  const { busy, error, ready, run } = useAction();
  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const ok = await run(() =>
      rpc('correct_teacher_attendance', {
        p_user: teacherId,
        p_center: centerId,
        p_work_date: date,
        p_status: String(f.get('status')),
        p_reason: String(f.get('reason')),
      }),
    );
    if (ok !== null) setOpen(false);
  }
  if (!open) {
    return (
      <button type="button" className={btnGhost} disabled={!ready} onClick={() => setOpen(true)}>
        تصحيح
      </button>
    );
  }
  return (
    <form method="post" onSubmit={onSubmit} className="flex flex-wrap items-center gap-2">
      <select name="status" defaultValue="excused" className={`${inputCls} w-28`} aria-label="الحالة">
        <option value="excused">معذور</option>
        <option value="present">حاضر</option>
        <option value="absent">غائب</option>
      </select>
      <input name="reason" required minLength={3} maxLength={500} placeholder="السبب (مثل انقطاع الكهرباء)" className={`${inputCls} w-56`} aria-label="سبب التصحيح" />
      <button type="submit" className={btnPrimary} disabled={busy || !ready}>
        حفظ
      </button>
      <button type="button" className={btnGhost} onClick={() => setOpen(false)}>
        إغلاق
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </form>
  );
}
