'use client';
// D246 / spec/102: «نشاط» خيار ثالث في الحضور. الطالب حاضر في نشاط: لا حفظ ولا مراجعة، بل نص النشاط.
// ونشاط الحلقة: نص واحد لمن شهده، والباقون غائبون (ق-3)، والمتوقف إجازةً والمنقطع خارج القائمة (D244).
import { useState } from 'react';
import { btnGhost, btnGold, btnPrimary, inputCls, Notice } from '@/components/ui';
import { attendanceBlocked } from '@/components/EnrollmentState';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import type { DayStudent } from './StudentWork';

export const hasActivity = (s: Pick<DayStudent, 'attendance'>) => !!s.attendance?.activity;

/** زر «نشاط» بجانب حاضر/غائب، ومربع النص عند اختياره أو إن كان للطالب نشاط */
export function StudentActivity({ circleId, date, student, disabled }: { circleId: string; date: string; student: DayStudent; disabled: boolean }) {
  const current = student.attendance?.activity ?? '';
  const [open, setOpen] = useState(false);
  const [text, setText] = useState(current);
  const { busy, error, ready, run } = useAction();
  if (attendanceBlocked(student)) return null;
  const editing = open || !!current;

  if (!editing) {
    return (
      <button type="button" className={btnGhost} disabled={disabled || !ready} onClick={() => setOpen(true)}>
        نشاط
      </button>
    );
  }
  const save = () =>
    run(
      () => rpc('record_student_attendance', { p_circle: circleId, p_work_date: date, p_items: [{ student_id: student.student_id, status: 'present', activity: text.trim() }] }),
      { success: 'سُجّل النشاط ✓', onOk: () => setOpen(false) },
    );
  return (
    <div className="space-y-2 rounded-xl border border-gold/40 bg-gold-soft p-3">
      <label className="grid gap-1 text-xs font-bold text-gold-700">
        النشاط (الطالب حاضر، ولا حفظ ولا مراجعة اليوم)
        <textarea className={inputCls} rows={2} maxLength={500} value={text} disabled={disabled} onChange={(e) => setText(e.target.value)} placeholder="مثال: مسابقة القرآن في المسجد" />
      </label>
      <div className="flex flex-wrap gap-2">
        <button type="button" className={btnPrimary} disabled={disabled || busy || !ready || !text.trim()} onClick={save}>
          {busy ? '…' : 'حفظ النشاط'}
        </button>
        {!current ? (
          <button type="button" className={btnGhost} onClick={() => { setOpen(false); setText(''); }}>
            إلغاء
          </button>
        ) : null}
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

/** «نشاط للحلقة»: نص واحد، واختيار من شهده (الكل افتراضياً)؛ ومن لم يُختر يُسجَّل غائباً */
export function CircleActivity({ circleId, date, students, existing, disabled }: { circleId: string; date: string; students: DayStudent[]; existing: string | null; disabled: boolean }) {
  const eligible = students.filter((s) => !attendanceBlocked(s));
  const [open, setOpen] = useState(false);
  const [text, setText] = useState(existing ?? '');
  const [picked, setPicked] = useState<Set<string>>(
    () => new Set(existing ? eligible.filter((s) => s.attendance?.activity === existing).map((s) => s.student_id) : eligible.map((s) => s.student_id)),
  );
  const { busy, error, ready, run } = useAction();
  const del = useAction();
  if (!eligible.length) return null;

  if (!open) {
    return (
      <div className="flex flex-wrap items-center gap-2">
        {existing ? <span className="rounded-xl bg-gold-soft px-3 py-2 text-sm font-bold text-navy">نشاط الحلقة: {existing}</span> : null}
        <button type="button" className={existing ? btnGhost : btnGold} disabled={disabled || !ready} onClick={() => setOpen(true)}>
          {existing ? 'تعديل النشاط' : 'نشاط للحلقة'}
        </button>
      </div>
    );
  }
  const toggle = (id: string) => setPicked((p) => { const n = new Set(p); if (n.has(id)) n.delete(id); else n.add(id); return n; });
  return (
    <div className="w-full space-y-3 rounded-2xl border border-gold/40 bg-white p-4 text-ink shadow-card">
      <label className="grid gap-1 text-sm font-bold text-gold-700">
        نشاط الحلقة
        <textarea className={inputCls} rows={2} maxLength={500} value={text} onChange={(e) => setText(e.target.value)} placeholder="مثال: رحلة إلى معرض الكتاب" />
      </label>
      <fieldset>
        <legend className="mb-1 text-xs font-bold text-ink-muted">من شهد النشاط؟ (من لم يُختر يُسجَّل غائباً)</legend>
        <div className="grid gap-1 sm:grid-cols-2">
          {eligible.map((s) => (
            <label key={s.student_id} className="flex items-center gap-2 rounded-lg px-2 py-1.5 text-sm hover:bg-navy-50">
              <input type="checkbox" checked={picked.has(s.student_id)} onChange={() => toggle(s.student_id)} />
              {s.name}
            </label>
          ))}
        </div>
      </fieldset>
      <div className="flex flex-wrap gap-2">
        <button
          type="button"
          className={btnPrimary}
          disabled={busy || !ready || !text.trim() || picked.size === 0}
          onClick={() => run(() => rpc('record_circle_activity', { p_circle: circleId, p_work_date: date, p_text: text.trim(), p_students: [...picked] }), { success: 'سُجّل نشاط الحلقة ✓', onOk: () => setOpen(false) })}
        >
          {busy ? '…' : `حفظ (${picked.size} حاضر، ${eligible.length - picked.size} غائب)`}
        </button>
        <button type="button" className={btnGhost} onClick={() => setOpen(false)}>إلغاء</button>
        {existing ? (
          <button
            type="button"
            className={btnGhost}
            disabled={del.busy || !del.ready}
            onClick={() => del.run(() => rpc('delete_circle_activity', { p_circle: circleId, p_work_date: date }), { onOk: () => setOpen(false) })}
          >
            حذف النشاط
          </button>
        ) : null}
      </div>
      {error || del.error ? <Notice kind="error">{error ?? del.error}</Notice> : null}
    </div>
  );
}
