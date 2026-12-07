'use client';

import { defaultProgramOf } from '@/lib/default-program';
import { useState, type FormEvent } from 'react';
import { ConfirmButton } from '@/components/ConfirmButton';
import { CredentialsBox } from '@/components/CredentialsBox';
import { btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { adminApi, rpc } from '@/lib/client-api';
import { STUDENT_STATUS } from '@/lib/labels';
import { useHifzPrograms } from '@/lib/use-hifz-programs';
import { useAction } from '@/lib/use-action';

export function StatusForm({ studentId, status, version }: { studentId: string; status: string; version: number }) {
  const { busy, error, done, ready, run } = useAction();
  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    await run(() => rpc('update_student', { p_student: studentId, p_status: String(f.get('status')), p_expected_version: version }), {
      success: 'حُدِّثت الحالة',
    });
  }
  return (
    <form method="post" onSubmit={onSubmit} className="flex flex-wrap items-end gap-2">
      <Field label="حالة الطالب" htmlFor="ss-status" hint="المغادرة والتخرج والإيقاف تُنهي تسجيلاته النشطة">
        <select id="ss-status" name="status" defaultValue={status} className={inputCls}>
          {Object.entries(STUDENT_STATUS).map(([k, v]) => (
            <option key={k} value={k}>
              {v.label}
            </option>
          ))}
        </select>
      </Field>
      <button type="submit" className={btnPrimary} disabled={busy || !ready}>
        {busy ? '…' : 'تحديث'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
      {done ? <Notice kind="success">{done}</Notice> : null}
    </form>
  );
}

export function ResetPassword({ profileId, login }: { profileId: string; login: string }) {
  const { busy, error, ready, run } = useAction();
  const [creds, setCreds] = useState<string | null>(null);
  if (creds) return <CredentialsBox title="كلمة مرور مؤقتة جديدة" login={login} password={creds} onClose={() => setCreds(null)} />;
  return (
    <div className="flex flex-wrap items-center gap-2">
      <button
        type="button"
        className={btnGhost}
        disabled={busy || !ready}
        onClick={() => run(() => adminApi<{ temporary_password: string }>(`/users/${profileId}/reset-password`, {}), { onOk: (d) => setCreds(d.temporary_password) })}
      >
        {busy ? 'جارٍ…' : 'إعادة تعيين كلمة المرور'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

export function GuardianCreate({ studentId, centerId }: { studentId: string; centerId: string }) {
  const { busy, error, ready, run } = useAction();
  const [open, setOpen] = useState(false);
  const [creds, setCreds] = useState<{ login: string; password: string } | null>(null);

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget;
    const f = new FormData(form);
    const phone = String(f.get('phone')).trim();
    await run(
      () =>
        adminApi<{ temporary_password: string }>('/users', {
          kind: 'guardian',
          full_name: String(f.get('full_name')),
          phone,
          center_id: centerId,
          guardian_of: [studentId],
        }),
      {
        onOk: (d) => {
          setCreds({ login: phone, password: d.temporary_password });
          form.reset();
        },
      },
    );
  }

  if (creds) return <CredentialsBox title="أُنشئ حساب ولي الأمر" login={creds.login} password={creds.password} onClose={() => setCreds(null)} />;
  if (!open) {
    return (
      <button type="button" className={btnGhost} onClick={() => setOpen(true)}>
        إضافة ولي أمر
      </button>
    );
  }
  return (
    <form method="post" onSubmit={onSubmit} className="grid gap-3 rounded-lg border border-line p-3 sm:grid-cols-2" noValidate>
      <Field label="اسم ولي الأمر" htmlFor="g-name">
        <input id="g-name" name="full_name" required minLength={2} className={inputCls} />
      </Field>
      <Field label="رقم الجوال (بصيغة دولية)" htmlFor="g-phone" hint="يدخل به ولي الأمر. مثال: +201012345678">
        <input id="g-phone" name="phone" required dir="ltr" pattern="\+[1-9][0-9]{6,14}" className={`${inputCls} text-left`} />
      </Field>
      <div className="flex flex-wrap items-center gap-2 sm:col-span-2">
        <button type="submit" className={btnPrimary} disabled={busy || !ready}>
          {busy ? 'جارٍ الإنشاء…' : 'إنشاء وربط بالطالب'}
        </button>
        <button type="button" className={btnGhost} onClick={() => setOpen(false)}>
          إغلاق
        </button>
        {error ? <Notice kind="error">{error}</Notice> : null}
      </div>
    </form>
  );
}

export function UnlinkGuardian({ guardianId, studentId }: { guardianId: string; studentId: string }) {
  return <ConfirmButton label="فك الربط" action={() => rpc('unlink_guardian', { p_guardian: guardianId, p_student: studentId })} />;
}

export function SetPrimaryGuardian({ guardianId, studentId, relation }: { guardianId: string; studentId: string; relation: string }) {
  const { busy, ready, run } = useAction();
  return (
    <button
      type="button"
      className={btnGhost}
      disabled={busy || !ready}
      onClick={() => run(() => rpc('link_guardian', { p_guardian: guardianId, p_student: studentId, p_relation: relation, p_is_primary: true }))}
    >
      جعله الأساسي
    </button>
  );
}

export interface EnrollOption {
  id: string;
  name: string;
  type: string;
  teacher: string | null;
  enrolled: number;
  capacity: number | null;
  programs: string[];
  default_program?: string | null;
}

export function EnrollInCircle({ studentId, circles }: { studentId: string; circles: EnrollOption[] }) {
  const { busy, error, ready, run } = useAction();
  const [circleId, setCircleId] = useState('');
  const chosen = circles.find((c) => c.id === circleId);
  const { rows: programRows, name: programName } = useHifzPrograms();
  // البرنامج المتوقف لا يُختار لتسجيل جديد (D128)
  const progs = chosen && chosen.type === 'hifz' ? chosen.programs.filter((p) => programRows.find((r) => r.code === p)?.active !== false) : [];
  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const program = progs.length ? String(f.get('program') || progs[0]) : null;
    await run(() => rpc('enroll_student', { p_student: studentId, p_circle: String(f.get('circle')), p_client_op_id: crypto.randomUUID(), ...(program ? { p_program: program } : {}) }));
  }
  if (!circles.length) return <p className="text-sm text-ink-muted">لا حلقات متاحة للتسجيل في مركزه.</p>;
  return (
    <form method="post" onSubmit={onSubmit} className="flex flex-wrap items-end gap-2">
      <Field label="تسجيل في حلقة أو دورة" htmlFor="ec-circle" hint="المعلم والمسجَّلون/السعة بجانب كل اسم؛ الممتلئة لا تُختار">
        <select id="ec-circle" name="circle" required value={circleId} onChange={(e) => setCircleId(e.target.value)} className={`${inputCls} min-w-72`}>
          <option value="" disabled>
            اختر حلقة أو دورة
          </option>
          {(
            [
              ['حلقات التحفيظ', circles.filter((c) => c.type === 'hifz')],
              ['الدورات', circles.filter((c) => c.type === 'course')],
            ] as const
          ).map(([label, list]) =>
            list.length ? (
              <optgroup key={label} label={label}>
                {list.map((c) => {
                  const full = c.capacity !== null && c.enrolled >= c.capacity;
                  return (
                    <option key={c.id} value={c.id} disabled={full}>
                      {c.name} — {c.teacher ?? 'بلا معلم'} — {c.enrolled}
                      {c.capacity ? ` / ${c.capacity}` : ''}
                      {full ? ' (ممتلئة)' : ''}
                    </option>
                  );
                })}
              </optgroup>
            ) : null,
          )}
        </select>
      </Field>
      {progs.length ? (
        <Field label="برنامج الطالب" htmlFor="ec-program" hint="يمكن تغييره بعد التسجيل">
          <select key={chosen?.id} id="ec-program" name="program" defaultValue={defaultProgramOf(progs, chosen?.default_program)} className={`${inputCls} min-w-44`}>
            {progs.map((p) => <option key={p} value={p}>{programName(p)}</option>)}
          </select>
        </Field>
      ) : null}
      <button type="submit" className={btnPrimary} disabled={busy || !ready}>
        {busy ? '…' : 'تسجيل'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </form>
  );
}

/**
 * نقطة البداية واتجاه الحفظ (D78، وتسميتهما بـD161): تنازلي (من سورة الفاتحة نزولاً) أو تصاعدي (من سورة الناس صعوداً بالسور)، والتسلسل يدور على الأجزاء الثلاثين.
 * يُضبط قبل أول إتمام جزء فقط (الخادم يرفض بعده).
 */
export function MemorizationPlanForm({ studentId, startJuz, direction }: { studentId: string; startJuz: number; direction: 'asc' | 'desc' }) {
  const { busy, error, done, ready, run } = useAction();
  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    await run(
      () => rpc('set_student_start_juz', { p_student: studentId, p_juz: Number(f.get('juz')), p_direction: String(f.get('direction')) }),
      { success: 'حُفظت خطة الحفظ' },
    );
  }
  return (
    <form method="post" onSubmit={onSubmit} className="space-y-3">
      <div className="grid grid-cols-2 gap-3">
        <Field label="يبدأ من الجزء" htmlFor="mp-juz">
          <select id="mp-juz" name="juz" defaultValue={startJuz} className={inputCls}>
            {Array.from({ length: 30 }, (_, i) => i + 1).map((j) => (
              <option key={j} value={j}>
                {j}
              </option>
            ))}
          </select>
        </Field>
        <Field label="اتجاه الحفظ" htmlFor="mp-dir">
          <select id="mp-dir" name="direction" defaultValue={direction} className={inputCls}>
            <option value="asc">تنازلي (من سورة الفاتحة نزولاً)</option>
            <option value="desc">تصاعدي (من سورة الناس صعوداً)</option>
          </select>
        </Field>
      </div>
      <p className="text-xs text-ink-muted">الختم بعد إتمام الأجزاء الثلاثين كلها، والتسلسل يدور من نقطة البداية. لا يتغير بعد أول إتمام.</p>
      <button type="submit" className={btnPrimary} disabled={busy || !ready}>
        {busy ? 'جارٍ الحفظ…' : 'حفظ خطة الحفظ'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
      {done ? <Notice kind="success">{done}</Notice> : null}
    </form>
  );
}

/**
 * تعديل برنامج الطالب في تسجيل قائم (D104)، بتاريخ نفاذ (spec/98): اليوم افتراضياً، أو تاريخ قادم (تغيير مجدول)،
 * أو ماضٍ للإدارة وحدها (minDate = بداية التسجيل لها، واليوم لغيرها؛ والخادم يتحقق).
 */
export function EnrollmentProgram({ enrollmentId, version, program, options, editable, today, minDate }: {
  enrollmentId: string; version: number; program: string | null; options: string[]; editable: boolean; today: string; minDate: string;
}) {
  const { busy, error, done, ready, run } = useAction();
  const { name: programName } = useHifzPrograms();
  const [choice, setChoice] = useState(program ?? '');
  const [from, setFrom] = useState(today);
  if (!program) return <span className="text-ink-muted">—</span>;
  if (!editable || options.length < 2) return <span>{programName(program)}</span>;
  const changed = choice !== program || from !== today;
  return (
    <span className="inline-flex flex-col gap-1">
      <span className="inline-flex flex-wrap items-center gap-2">
        <select aria-label="برنامج الطالب" value={choice} disabled={busy || !ready} onChange={(e) => setChoice(e.target.value)} className={`${inputCls} h-9 min-w-40 py-0`}>
          {options.map((p) => <option key={p} value={p}>{programName(p)}</option>)}
        </select>
        {changed ? (
          <>
            <label className="inline-flex items-center gap-1 text-xs font-bold text-gold-700">
              من تاريخ :
              <input type="date" aria-label="تاريخ نفاذ البرنامج" value={from} min={minDate} onChange={(e) => setFrom(e.target.value)} className={`${inputCls} h-9 w-40 py-0`} />
            </label>
            <button
              type="button"
              className={btnPrimary}
              disabled={busy || !ready || !from}
              onClick={() =>
                run(() => rpc('set_enrollment_program', { p_enrollment: enrollmentId, p_program: choice, p_expected_version: version, p_valid_from: from }), {
                  success: from > today ? `يصبح البرنامج «${programName(choice)}» من ${from}` : 'حُفظ البرنامج',
                })
              }
            >
              {busy ? '…' : 'حفظ'}
            </button>
          </>
        ) : null}
      </span>
      {error ? <Notice kind="error">{error}</Notice> : null}
      {done ? <Notice kind="success">{done}</Notice> : null}
    </span>
  );
}

/** إلغاء تغيير برنامج مجدول لم يحلّ تاريخه (spec/98) */
export function CancelScheduledProgram({ enrollmentId, from }: { enrollmentId: string; from: string }) {
  const { busy, error, ready, run } = useAction();
  return (
    <>
      <button
        type="button"
        className="text-xs font-bold text-navy underline disabled:opacity-50"
        disabled={busy || !ready}
        onClick={() => run(() => rpc('cancel_scheduled_program', { p_enrollment: enrollmentId, p_valid_from: from }))}
      >
        {busy ? '…' : 'إلغاء'}
      </button>
      {error ? <span className="text-xs text-bad"> {error}</span> : null}
    </>
  );
}

/**
 * رصد اختبار برنامج التحفيظ (spec/105): للبرنامج الذي له اختبار نهائي. الدرجة من 100، والنجاح (≥ درجة نجاح البرنامج)
 * يتطلب البرنامج التالي وينفذ من تاريخ الاختبار. المعلم ضمن الشهر الجاري، وما قبله للإدارة (والخادم يتحقق).
 */
export function ProgramExam({ enrollmentId, program, options, today }: { enrollmentId: string; program: string | null; options: string[]; today: string }) {
  const { busy, error, done, ready, run } = useAction();
  const { rows, name: programName } = useHifzPrograms();
  const [open, setOpen] = useState(false);
  const [mark, setMark] = useState('');
  const [date, setDate] = useState(today);
  const [next, setNext] = useState('');
  const [notes, setNotes] = useState('');
  const p = rows.find((r) => r.code === program);
  if (!p?.has_exam) return null;
  if (!open) {
    return (
      <button type="button" className="text-xs font-bold text-navy hover:underline" onClick={() => setOpen(true)}>
        رصد اختبار {p.name}
      </button>
    );
  }
  const m = mark.trim() === '' ? null : Number(mark);
  const valid = m !== null && !Number.isNaN(m) && m >= 0 && m <= 100;
  const passed = valid && m! >= p.exam_pass_mark;
  return (
    <div className="mt-1 grid gap-2 rounded-xl border border-line bg-navy-50 p-3 text-sm">
      <p className="font-bold text-navy">اختبار {p.name} · النجاح من {p.exam_pass_mark}</p>
      <div className="flex flex-wrap items-center gap-2">
        <label className="inline-flex items-center gap-1 text-xs font-bold text-gold-700">
          الدرجة (من 100) :
          <input value={mark} onChange={(e) => setMark(e.target.value)} inputMode="decimal" dir="ltr" aria-label="درجة الاختبار" className={`${inputCls} h-9 w-20 py-0 text-center`} />
        </label>
        <label className="inline-flex items-center gap-1 text-xs font-bold text-gold-700">
          تاريخ الاختبار :
          <input type="date" value={date} max={today} onChange={(e) => setDate(e.target.value)} aria-label="تاريخ الاختبار" className={`${inputCls} h-9 w-40 py-0`} />
        </label>
        {valid ? <span className={`text-xs font-bold ${passed ? 'text-ok-fg' : 'text-bad-fg'}`}>{passed ? 'ناجح' : 'راسب: يبقى في برنامجه'}</span> : null}
      </div>
      {passed ? (
        <label className="inline-flex flex-wrap items-center gap-1 text-xs font-bold text-gold-700">
          ينتقل إلى برنامج :
          <select value={next} onChange={(e) => setNext(e.target.value)} aria-label="البرنامج التالي" className={`${inputCls} h-9 min-w-40 py-0`}>
            <option value="">— اختر —</option>
            {options.filter((o) => o !== program).map((o) => <option key={o} value={o}>{programName(o)}</option>)}
          </select>
        </label>
      ) : null}
      <input value={notes} onChange={(e) => setNotes(e.target.value)} maxLength={500} placeholder="ملاحظات (اختياري)" aria-label="ملاحظات الاختبار" className={inputCls} />
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
      <div className="flex gap-2">
        <button
          type="button"
          className={btnPrimary}
          disabled={busy || !ready || !valid || !date || (passed && !next)}
          onClick={() =>
            run(() => rpc('record_program_exam', { p_enrollment: enrollmentId, p_mark: m, p_exam_date: date, p_next_program: passed ? next : null, p_notes: notes }), {
              success: passed ? `رُصد النجاح، وينتقل إلى ${programName(next)} من ${date}` : 'رُصدت الدرجة',
              onOk: () => setOpen(false),
            })
          }
        >
          حفظ الدرجة
        </button>
        <button type="button" className={btnGhost} onClick={() => setOpen(false)}>إلغاء</button>
      </div>
    </div>
  );
}
