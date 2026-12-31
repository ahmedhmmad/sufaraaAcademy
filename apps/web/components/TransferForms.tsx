'use client';

// النقل (D103): طالب بين حلقات مركزه، أو إلى مركز آخر (الإدارة)، وعضو طاقم من مركز إلى آخر (الإدارة).
import { useState, type FormEvent } from 'react';
import { ConfirmButton } from '@/components/ConfirmButton';
import { LeavingCircles, MoveStatus, RemoveFromCenter, ReturningCircles, useStaffMove } from '@/components/StaffCircles';
import { btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

type Opt = { id: string; name: string };

export function TransferStudentCircle({ studentId, enrollments, circles }: { studentId: string; enrollments: (Opt & { type: string })[]; circles: (Opt & { type: string })[] }) {
  const { busy, error, done, ready, run } = useAction();
  const [from, setFrom] = useState(enrollments.length === 1 ? enrollments[0]!.id : '');
  // D300: من حلقة إلى حلقة، ومن دورة إلى دورة
  const kind = enrollments.find((o) => o.id === from)?.type;
  if (!enrollments.length || !circles.length) return null;
  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    await run(() => rpc('transfer_student', { p_student: studentId, p_from_enrollment: String(f.get('from')), p_to_circle: String(f.get('to')) }), { success: 'نُقل الطالب' });
  }
  return (
    <form method="post" onSubmit={onSubmit} className="mt-4 flex flex-wrap items-end gap-2 border-t border-line-soft pt-4">
      <Field label="نقل من" htmlFor="tc-from">
        <select id="tc-from" name="from" required value={from} onChange={(e) => setFrom(e.target.value)} className={`${inputCls} min-w-52`}>
          <option value="" disabled>اختر التسجيل الحالي</option>
          {enrollments.map((o) => <option key={o.id} value={o.id}>{o.name}</option>)}
        </select>
      </Field>
      <Field label="إلى" htmlFor="tc-to" hint="في المركز نفسه ومن النوع نفسه؛ ينتهي هذا التسجيل بحالة «منقول» وتبقى تسجيلاته الأخرى">
        <select key={kind} id="tc-to" name="to" required defaultValue="" className={`${inputCls} min-w-52`}>
          <option value="" disabled>اختر الوجهة</option>
          {circles.filter((o) => o.type === kind).map((o) => <option key={o.id} value={o.id}>{o.name}</option>)}
        </select>
      </Field>
      <button type="submit" className={btnPrimary} disabled={busy || !ready}>{busy ? '…' : 'نقل'}</button>
      {done ? <Notice kind="success">{done}</Notice> : null}
      {error ? <Notice kind="error">{error}</Notice> : null}
    </form>
  );
}

export function TransferStudentCenter({ studentId, version, centers }: { studentId: string; version: number; centers: Opt[] }) {
  const [to, setTo] = useState('');
  if (!centers.length) return null;
  return (
    <div className="mt-4 space-y-2 border-t border-line-soft pt-4">
      <Field label="نقل إلى مركز آخر (للإدارة)" htmlFor="tcc-to" hint="ينتقل مركزه الأساسي وينتهي تسجيله في حلقة التحفيظ (منقول)، وتبقى دوراته وأعماله السابقة؛ ثم يُسجَّل في حلقة المركز الجديد">
        <select id="tcc-to" value={to} onChange={(e) => setTo(e.target.value)} className={`${inputCls} min-w-52`}>
          <option value="">اختر المركز</option>
          {centers.map((o) => <option key={o.id} value={o.id}>{o.name}</option>)}
        </select>
      </Field>
      {to ? (
        <ConfirmButton
          label="نقل إلى هذا المركز"
          confirmLabel="تأكيد النقل"
          tone="ghost"
          action={() => rpc('transfer_student', { p_student: studentId, p_to_center: to, p_expected_version: version })}
        />
      ) : null}
    </div>
  );
}

/** إزالة عضو الطاقم (معلم أو موظف) من مركز: تنتهي عضويته وإسناده لحلقاته، ويبقى حسابه ومنصبه العام (D166). */
export function RemoveStaffFromCenter({ userId, centers }: { userId: string; centers: Opt[] }) {
  if (!centers.length) return null;
  return (
    <div className="space-y-2">
      {centers.map((c) => (
        <div key={c.id} className="flex flex-wrap items-center justify-between gap-2">
          <span className="text-sm font-bold text-navy">{c.name}</span>
          <RemoveFromCenter userId={userId} centerId={c.id} />
        </div>
      ))}
      <p className="text-xs text-ink-muted">تنتهي عضويته وإسناده لحلقات المركز بتاريخ اليوم. يبقى حسابه ومنصبه العام وسجلاته السابقة.</p>
    </div>
  );
}

export function TransferStaff({ userId, fromCenters, toCenters }: { userId: string; fromCenters: Opt[]; toCenters: Opt[] }) {
  const { busy, error, done, ready, run } = useAction();
  const [from, setFrom] = useState(fromCenters.length === 1 ? fromCenters[0]!.id : '');
  const [to, setTo] = useState('');
  const picked = !!from && !!to && from !== to;
  const move = useStaffMove(userId, picked ? from : null, picked ? to : null);
  if (!fromCenters.length || !toCenters.length) return null;
  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!move.ready) return;
    await run(() => rpc('transfer_staff', { p_user: userId, p_from_center: from, p_to_center: to, p_circles: move.circles, p_restore: move.restore }), {
      success: 'نُقل العضو',
      onOk: () => { setFrom(''); setTo(''); },
    });
  }
  return (
    <form method="post" onSubmit={onSubmit} className="space-y-3">
      <p className="text-sm font-bold text-navy">نقل إلى مركز آخر</p>
      <div className="flex flex-wrap items-end gap-2">
        <Field label="من" htmlFor="ts-from">
          <select id="ts-from" name="from" required value={from} onChange={(e) => setFrom(e.target.value)} className={`${inputCls} min-w-40`}>
            <option value="" disabled>المركز الحالي</option>
            {fromCenters.map((o) => <option key={o.id} value={o.id}>{o.name}</option>)}
          </select>
        </Field>
        <Field label="إلى" htmlFor="ts-to">
          <select id="ts-to" name="to" required value={to} onChange={(e) => setTo(e.target.value)} className={`${inputCls} min-w-40`}>
            <option value="" disabled>المركز الجديد</option>
            {toCenters.filter((o) => o.id !== from).map((o) => <option key={o.id} value={o.id}>{o.name}</option>)}
          </select>
        </Field>
      </div>
      <MoveStatus move={move} />
      <LeavingCircles move={move} showMove />
      <ReturningCircles move={move} />
      <button type="submit" className={btnPrimary} disabled={busy || !ready || !move.ready}>{busy ? '…' : 'نقل'}</button>
      <p className="text-xs text-ink-muted">تنتهي عضويته وإسناده لحلقات المركز القديم بتاريخ اليوم، وتُنشأ له عضوية بالدور نفسه في المركز الجديد. لا يُنقل مشرف المركز قبل استبداله.</p>
      {done ? <Notice kind="success">{done}</Notice> : null}
      {error ? <Notice kind="error">{error}</Notice> : null}
    </form>
  );
}
