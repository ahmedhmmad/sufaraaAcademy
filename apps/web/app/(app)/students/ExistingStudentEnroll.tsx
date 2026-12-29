'use client';

// D186 (spec/79): المعلم يضيف إلى حلقته طالباً موجوداً في مركزه بلا تسجيل نشط (منسحب، أو مستورد بلا حلقة).
// وفي الدورة (D296): يطلب ضم طالب مركز آخر بهويته (وطلاب مركزها في CourseStudentPicker).
// البحث بمطابقة تامة لرقم الهوية عبر خادم التطبيق (البصمة بمفتاحه)، ولا تصفُّح. ومن في حلقة أخرى يُنقل بطلب نقل (D154).
import { defaultProgramOf } from '@/lib/default-program';
import { useRouter } from 'next/navigation';
import { useState, type FormEvent } from 'react';
import { btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { adminApi, rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { JoinRequest } from './JoinRequest';
import type { TeacherFormCircle } from './TeacherStudentForm';

interface Found { id: string; full_name: string; gender: string | null; last_circle: string | null; ended_on: string | null }
type FindResult = { found: true; student: Found } | { found: false; reason?: 'in_other_circle' | 'already_in_circle' | 'student_inactive' | 'join_request_pending' | 'other_center'; student?: { id: string; full_name: string; center: string } };

const REASON: Record<string, string> = {
  in_other_circle: 'الطالب مسجَّل في حلقة أخرى: يُنقل بطلب نقل من مشرف المركز.',
  already_in_circle: 'الطالب مسجَّل في هذه الحلقة.',
  student_inactive: 'حساب الطالب موقوف: راجع مشرف المركز.',
  join_request_pending: 'أُرسل طلب ضمه من قبل، وينتظر الموافقة.',
};

export function ExistingStudentEnroll({ circles, hifzPrograms }: { circles: TeacherFormCircle[]; hifzPrograms: { code: string; name: string }[] }) {
  const router = useRouter();
  const { busy, error, done, ready, run } = useAction();
  const [circleId, setCircleId] = useState(circles[0]?.id ?? '');
  const [nid, setNid] = useState('');
  const [result, setResult] = useState<FindResult | null>(null);
  const [program, setProgram] = useState('');
  const circle = circles.find((c) => c.id === circleId) ?? null;
  const offered = circle?.type === 'hifz' ? hifzPrograms.filter((p) => circle.programs.includes(p.code)) : [];

  const isCourse = circle?.type === 'course';

  async function onFind(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setResult(null);
    await run(() => adminApi<FindResult>(`/circles/${circleId}/find-student`, { national_id: nid }), {
      refresh: false,
      onOk: (r) => {
        setResult(r);
        setProgram(defaultProgramOf(offered.map((p) => p.code), circle?.default_program));
      },
    });
  }

  async function onEnroll() {
    if (!result?.found) return;
    const id = result.student.id;
    await run(() => rpc('enroll_student', { p_student: id, p_circle: circleId, p_client_op_id: crypto.randomUUID(), p_program: program || null }), {
      ...(isCourse ? { success: `سُجِّل ${result.student.full_name} في «${circle?.name ?? ''}»` } : {}),
      refresh: false,
      onOk: () => {
        // في الدورة يبقى المعلم في الشاشة ليضيف غيره
        if (!isCourse) return router.push(`/students/${id}`);
        setResult(null);
        setNid('');
        router.refresh();
      },
    });
  }

  return (
    <div className="space-y-4">
        {circles.length > 1 ? (
          <Field label="الحلقة" htmlFor="ex-circle">
            <select id="ex-circle" value={circleId} onChange={(e) => { setCircleId(e.target.value); setResult(null); }} className={inputCls}>
              {circles.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
            </select>
          </Field>
        ) : null}
      {isCourse ? <p className="text-sm text-ink-muted">اكتب رقم هوية الطالب، ثم أرسل طلب ضمه. ينضم بعد موافقة مشرف مركزه ثم مشرف مركزك، ويبقى في مركزه وحلقته.</p> : null}
      <form onSubmit={onFind} className="grid gap-3 sm:grid-cols-[1fr_auto] sm:items-end" noValidate>
        <Field label="رقم هوية الطالب" htmlFor="ex-nid" hint={isCourse ? 'مطابقة تامة لرقم الهوية' : 'مطابقة تامة، في طلاب مركزك'}>
          <input id="ex-nid" value={nid} onChange={(e) => setNid(e.target.value)} inputMode="numeric" dir="ltr" maxLength={40} required className={inputCls} />
        </Field>
        <button type="submit" className={btnPrimary} disabled={busy || !ready || !nid.trim() || !circleId}>
          {busy && !result ? 'جارٍ البحث…' : 'بحث'}
        </button>
      </form>

      {result && !result.found && result.reason === 'other_center' && result.student ? (
        <JoinRequest key={result.student.id} circleId={circleId} circleName={circle?.name ?? ''} student={result.student} />
      ) : result && !result.found ? (
        <Notice kind="error">{(result.reason && REASON[result.reason]) || (isCourse ? 'لا طالب بهذا الرقم. أضفه طالباً جديداً.' : 'لا طالب بهذا الرقم في مركزك. أضفه طالباً جديداً.')}</Notice>
      ) : null}

      {result?.found ? (
        <div className="rounded-xl border border-gold bg-gold-soft p-4">
          <div className="text-lg font-bold text-navy">{result.student.full_name}</div>
          {circle?.type === 'hifz' ? (
            <div className="mt-1 text-sm text-ink-muted">
              {result.student.last_circle ? `آخر حلقة: ${result.student.last_circle}${result.student.ended_on ? `، انتهى تسجيله في ${result.student.ended_on}` : ''}` : 'لم يُسجَّل في حلقة من قبل'}
            </div>
          ) : null}
          <div className="mt-3 flex flex-wrap items-end gap-3">
            {offered.length ? (
              <Field label="البرنامج" htmlFor="ex-program">
                <select id="ex-program" value={program} onChange={(e) => setProgram(e.target.value)} className={inputCls}>
                  {offered.map((p) => <option key={p.code} value={p.code}>{p.name}</option>)}
                </select>
              </Field>
            ) : null}
            <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={onEnroll}>
              {busy ? 'جارٍ التسجيل…' : `تسجيل في «${circle?.name ?? ''}»`}
            </button>
          </div>
        </div>
      ) : null}

      {error ? <Notice kind="error">{error}</Notice> : done && !result ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}
