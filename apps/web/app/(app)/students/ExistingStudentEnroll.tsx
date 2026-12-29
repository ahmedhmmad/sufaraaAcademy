'use client';

// «من مركز آخر» (D296، D300): بمطابقة تامة لرقم الهوية عبر خادم التطبيق (البصمة بمفتاحه)، ولا تصفُّح.
// الدورة: طلب ضم ويبقى في مركزه وحلقته. حلقة التحفيظ: طلب نقل إلى المركز. وكلاهما بموافقة المشرفَين.
import { useRouter } from 'next/navigation';
import { useState, type FormEvent } from 'react';
import { btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { adminApi, rpc } from '@/lib/client-api';
import { FIND_REASON, type FindResult } from '@/lib/student-find';
import { useAction } from '@/lib/use-action';
import { HifzEnrollCard } from './HifzEnrollCard';
import { JoinRequest } from './JoinRequest';
import type { TeacherFormCircle } from './TeacherStudentForm';

export function ExistingStudentEnroll({ circle, hifzPrograms }: { circle: TeacherFormCircle; hifzPrograms: { code: string; name: string }[] }) {
  const router = useRouter();
  const { busy, error, done, ready, run } = useAction();
  const [nid, setNid] = useState('');
  const [result, setResult] = useState<FindResult | null>(null);
  const [saved, setSaved] = useState<string | null>(null);
  const isCourse = circle.type === 'course';

  async function onFind(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setResult(null);
    setSaved(null);
    await run(() => adminApi<FindResult>(`/circles/${circle.id}/find-student`, { national_id: nid }), { refresh: false, onOk: setResult });
  }

  const reset = () => {
    setResult(null);
    setNid('');
  };
  const other = result && !result.found ? result.student ?? result.transfer : undefined;

  return (
    <div className="space-y-4">
      <p className="text-sm text-ink-muted">
        {isCourse
          ? 'اكتب رقم هوية الطالب، ثم أرسل طلب ضمه. ينضم بعد موافقة مشرف مركزه ثم مشرف مركزك، ويبقى في مركزه وحلقته.'
          : 'اكتب رقم هوية الطالب، ثم أرسل طلب نقله. ينتقل إلى مركزك وحلقتك بعد موافقة مشرف مركزه ثم مشرف مركزك.'}
      </p>
      <form onSubmit={onFind} className="grid gap-3 sm:grid-cols-[1fr_auto] sm:items-end" noValidate>
        <Field label="رقم هوية الطالب" htmlFor="ex-nid" hint="مطابقة تامة لرقم الهوية">
          <input id="ex-nid" value={nid} onChange={(e) => setNid(e.target.value)} inputMode="numeric" dir="ltr" maxLength={40} required className={inputCls} />
        </Field>
        <button type="submit" className={btnPrimary} disabled={busy || !ready || !nid.trim()}>
          {busy && !result ? 'جارٍ البحث…' : 'بحث'}
        </button>
      </form>

      {other ? (
        <JoinRequest key={other.id} circle={circle} student={other} hifzPrograms={hifzPrograms} />
      ) : result && !result.found ? (
        <Notice kind="error">{(result.reason && FIND_REASON[result.reason]) || 'لا طالب بهذا الرقم. أضفه طالباً جديداً.'}</Notice>
      ) : null}

      {result?.found ? (
        isCourse ? (
          <div className="space-y-3 rounded-xl border border-gold bg-gold-soft p-4">
            <div className="text-lg font-bold text-navy">{result.student.full_name}</div>
            <button type="button" className={btnPrimary} disabled={busy || !ready}
              onClick={() => run(() => rpc('enroll_student', { p_student: result.student.id, p_circle: circle.id, p_client_op_id: crypto.randomUUID(), p_program: null }), {
                success: `سُجِّل ${result.student.full_name} في «${circle.name}»`,
                refresh: false,
                onOk: () => { reset(); router.refresh(); },
              })}>
              {busy ? 'جارٍ التسجيل…' : `تسجيله في «${circle.name}»`}
            </button>
          </div>
        ) : (
          <HifzEnrollCard circle={circle} student={{ id: result.student.id, full_name: result.student.full_name, current_circle: result.student.current_circle ?? null }} hifzPrograms={hifzPrograms}
            onDone={(m) => { reset(); setSaved(m); }} />
        )
      ) : null}

      {error ? <Notice kind="error">{error}</Notice> : !result && (saved || done) ? <Notice kind="success">{saved || done}</Notice> : null}
    </div>
  );
}
