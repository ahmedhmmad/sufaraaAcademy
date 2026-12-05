'use client';

import { useState, type FormEvent } from 'react';
import { btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { AttendanceBlockedNote } from '@/components/EnrollmentState';
import { attendanceBlocked } from '@/lib/enrollment-state';
import { StudentActivity } from './Activity';
import { AddProgramWork, ATTENDANCE_AR, isBook, ProgramBar, WorkRow, type AttendanceStatus, type DayStudent } from './StudentWork';

const ON: Record<AttendanceStatus, string> = {
  present: 'bg-ok-fg text-white border-ok-fg',
  absent: 'bg-bad-fg text-white border-bad-fg',
};

/** طالب في دورة: الحضور وملاحظة المعلم، وكتاب الدورة إن ضُبط (D142): تقدّمه في الكتاب وقراءة اليوم من صفحة إلى صفحة. لا حفظ ولا مراجعة. */
export function CourseAttendance({ circleId, date, student, disabled, compact = false, onSaved }: { circleId: string; date: string; student: DayStudent; disabled: boolean; compact?: boolean; onSaved?: () => void }) {
  const { busy, error, ready, run } = useAction();
  const [note, setNote] = useState(student.attendance?.note ?? '');
  const current = student.attendance?.status ?? null;

  // D246: زرا الحضور يزيلان النشاط، وحفظ الملاحظة يبقيه (بلا مفتاح activity)
  const save = (status: AttendanceStatus, n: string, keepActivity = false) =>
    run(() => rpc('record_student_attendance', { p_circle: circleId, p_work_date: date, p_items: [{ student_id: student.student_id, status, note: n.trim() || null, ...(keepActivity ? {} : { activity: null }) }] }), { onOk: () => onSaved?.() });

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    if (current) await save(current, note, true);
  }

  return (
    <div className={compact ? 'space-y-3' : 'space-y-3'}>
      <div className="grid grid-cols-2 gap-1.5" role="group" aria-label="حضور الطالب">
        {(Object.keys(ATTENDANCE_AR) as AttendanceStatus[]).map((s) => (
          <button
            key={s}
            type="button"
            aria-pressed={current === s}
            disabled={busy || !ready || disabled || attendanceBlocked(student)}
            onClick={() => save(s, note)}
            className={`h-10 rounded-xl border text-sm font-bold transition disabled:opacity-60 ${current === s ? ON[s] : 'border-line bg-white text-ink-muted hover:bg-navy-50'}`}
          >
            {ATTENDANCE_AR[s]}
          </button>
        ))}
      </div>
      <AttendanceBlockedNote s={student} />
      <StudentActivity key={student.student_id + (student.attendance?.activity ?? '')} circleId={circleId} date={date} student={student} disabled={disabled} />
      <form onSubmit={onSubmit} className="flex items-stretch gap-2">
        <input
          value={note}
          onChange={(e) => setNote(e.target.value)}
          maxLength={500}
          disabled={disabled || !current}
          placeholder={current ? 'ملاحظة المعلم (اختيارية)…' : 'سجّل الحضور أولاً لإضافة ملاحظة'}
          aria-label="ملاحظة المعلم"
          className={`${inputCls} min-w-0 flex-1`}
        />
        <button type="submit" className={btnPrimary} disabled={busy || !ready || disabled || !current || note === (student.attendance?.note ?? '')}>
          {busy ? '…' : 'حفظ'}
        </button>
      </form>
      {error ? <Notice kind="error">{error}</Notice> : null}
      {isBook(student) ? (
        <div className="space-y-2 border-t border-line pt-3">
          <ProgramBar student={student} />
          {student.work.length ? (
            <ul className="divide-y divide-line text-sm">
              {student.work.map((w) => (
                <WorkRow key={w.id} w={w} />
              ))}
            </ul>
          ) : null}
          {!disabled && current && current !== 'absent' && !student.work.some((w) => w.kind === 'reading') ? (
            <AddProgramWork circleId={circleId} date={date} student={student} />
          ) : null}
        </div>
      ) : null}
    </div>
  );
}
