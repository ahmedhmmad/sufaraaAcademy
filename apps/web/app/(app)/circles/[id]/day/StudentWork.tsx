'use client';

import { useState, type FormEvent } from 'react';
import { Badge, btnGhost, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { formatQuarters, pagesToQuarters } from '@/lib/quarters';
import { useAction } from '@/lib/use-action';

export interface WorkRecord {
  id: string;
  kind: 'new_memorization' | 'review' | 'new_assignment' | 'reading' | 'tathbeet';
  quarters: number;
  note: string | null;
  version: number;
  fulfills_id: string | null;
  start_idx: number | null;
  end_idx: number | null;
}
export type AttendanceStatus = 'present' | 'absent' | 'late' | 'excused';
export const ATTENDANCE_AR: Record<AttendanceStatus, string> = { present: 'حاضر', late: 'متأخر', absent: 'غائب', excused: 'معذور' };

export interface DayStudent {
  student_id: string;
  name: string;
  progress: {
    current_juz: number;
    quarters_in_current_juz: number;
    juz_limit_quarters: number;
    juz_completion_pending: boolean;
    total_new_quarters: number;
  } | null;
  program: string | null;
  /** برنامج الطالب من «برامج التحفيظ» (D128): اسمه وطريقة قياسه وكتابه */
  program_info?: { name: string; measure: 'quran' | 'book' | 'pages'; book_title: string | null; book_pages: number | null } | null;
  program_progress: { pages_done: number; total_pages: number; percent: number; last_page: number | null; sessions: number; completed_at: string | null } | null;
  attendance: { status: AttendanceStatus; note: string | null } | null;
  work: WorkRecord[];
  open_assignments: { id: string; work_date: string; quarters: number; note: string | null }[];
}

const KIND_AR: Record<WorkRecord['kind'], string> = { new_memorization: 'حفظ جديد', review: 'مراجعة', new_assignment: 'واجب جديد', reading: 'قراءة', tathbeet: 'تثبيت' };
const KIND_TONE = { new_memorization: 'green', review: 'navy', new_assignment: 'gold', reading: 'navy', tathbeet: 'gold' } as const;
const QUICK = [1, 2, 4, 6, 8, 12];
const chipCls = 'h-10 rounded-xl border-[1.5px] px-3.5 text-sm font-bold tabular-nums transition';
const chipOn = 'border-gold bg-gold-soft text-navy';
const chipOff = 'border-line bg-white text-ink-muted hover:bg-navy-50';

export function StudentWork({
  circleId,
  date,
  student,
  canConfirmJuz,
  disabled,
  collapsible = false,
}: {
  circleId: string;
  date: string;
  student: DayStudent;
  canConfirmJuz: boolean;
  disabled: boolean;
  /** في القوائم الطويلة: صف مختصر (الاسم والحضور) ويُفتح التسجيل بضغطة */
  collapsible?: boolean;
}) {
  const [open, setOpen] = useState(false);
  const p = student.progress;
  const limit = p?.juz_limit_quarters ?? 80;
  const inJuz = p?.quarters_in_current_juz ?? 0;
  const pct = Math.min(100, Math.round((inJuz / limit) * 100));
  const isProg = isProgramWork(student);

  if (collapsible && !open) {
    const todayText = student.work.length ? student.work.map((w) => `${(w.kind === 'reading' || w.kind === 'tathbeet') && student.program_info ? student.program_info.name : KIND_AR[w.kind]} ${formatQuarters(w.quarters)}`).join(' · ') : null;
    return (
      <section className="rounded-2xl border border-line bg-white p-3 shadow-card sm:p-4">
        <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-2">
          <div className="min-w-0">
            <h2 className="truncate text-base font-extrabold text-primary-container">{student.name}</h2>
            <p className={`text-xs ${todayText ? 'font-bold text-ok-fg' : 'text-ink-muted'}`}>{todayText ? `سُجّل اليوم: ${todayText}` : 'لم يُسجَّل له شيء اليوم'}</p>
          </div>
          <AttendanceButtons circleId={circleId} date={date} studentId={student.student_id} current={student.attendance?.status ?? null} disabled={disabled} />
        </div>
        <button type="button" onClick={() => setOpen(true)} className={`mt-2 inline-flex h-10 w-full items-center justify-center rounded-xl border-[1.5px] text-sm font-bold transition ${p?.juz_completion_pending && canConfirmJuz ? 'border-gold bg-gold-soft text-navy' : 'border-line text-primary-container hover:bg-navy-50'}`}>
          {p?.juz_completion_pending && canConfirmJuz ? 'أتمّ الجزء: اضغط للتأكيد' : disabled ? 'عرض التفاصيل' : student.work.length ? 'تعديل ما سُجّل أو إضافة' : 'تسجيل الحفظ والمراجعة'}
        </button>
      </section>
    );
  }

  return (
    <Card>
      <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
        <div className="flex min-w-0 items-center gap-3">
          <span className="flex h-12 w-12 shrink-0 items-center justify-center rounded-2xl ui-avatar bg-navy-gradient text-xl font-extrabold text-gold-300" aria-hidden="true">
            {student.name.trim().charAt(0)}
          </span>
          <div className="min-w-0">
            <h2 className="truncate text-lg font-extrabold text-primary-container">{student.name}</h2>
            <p className="text-xs text-ink-muted tabular-nums">{isProg ? programLabel(student) : `الجزء ${p?.current_juz ?? 1} · إجمالي الحفظ ${formatQuarters(p?.total_new_quarters ?? 0)}`}</p>
          </div>
        </div>
        <AttendanceButtons circleId={circleId} date={date} studentId={student.student_id} current={student.attendance?.status ?? null} disabled={disabled} />
      </div>
      {collapsible ? (
        <button type="button" onClick={() => setOpen(false)} className="mb-3 text-sm font-bold text-ink-muted hover:underline">
          إغلاق ▲
        </button>
      ) : null}
      {isProg ? <ProgramBar student={student} /> : null}
      <div hidden={isProg} className={`mb-4 rounded-xl border p-3 ${p?.juz_completion_pending ? 'border-gold/50 bg-gold-50' : 'border-line bg-navy-50/50'}`}>
        <div className="mb-1.5 flex items-center justify-between text-xs font-bold">
          <span className="text-primary-container">الجزء {p?.current_juz ?? 1}</span>
          <span className="tabular-nums text-ink-muted">
            {formatQuarters(inJuz)} من {formatQuarters(limit)} ({pct}%)
          </span>
        </div>
        <div className="h-2 overflow-hidden rounded-full bg-white" role="progressbar" aria-valuenow={pct} aria-valuemin={0} aria-valuemax={100} aria-label="تقدم الجزء الحالي">
          <div className={`h-full rounded-full ${p?.juz_completion_pending ? 'bg-gold-gradient' : 'bg-primary-container'}`} style={{ width: `${pct}%` }} />
        </div>
      </div>

      {p?.juz_completion_pending && canConfirmJuz ? <JuzConfirm studentId={student.student_id} excess={inJuz - limit} /> : null}

      {student.work.length ? (
        <ul className="mb-3 divide-y divide-line-soft text-sm">
          {student.work.map((w) => (
            <WorkRow key={w.id} w={w} />
          ))}
        </ul>
      ) : (
        <p className="mb-3 text-sm text-ink-muted">لا أعمال مسجَّلة لهذا الطالب في هذا اليوم.</p>
      )}

      {!disabled ? (isProg ? <AddProgramWork circleId={circleId} date={date} student={student} /> : <AddWork circleId={circleId} date={date} student={student} />) : null}
    </Card>
  );
}

/** حضور الطالب في اليوم: مفتاح مقطّع بأربع حالات بألوان الحالات (DESIGN.md). لا يمنع تسجيل أعماله. */
const ATT_STYLE: Record<AttendanceStatus, string> = {
  present: 'bg-ok-fg text-white border-ok-fg',
  late: 'bg-warn-fg text-white border-warn-fg',
  absent: 'bg-bad-fg text-white border-bad-fg',
  excused: 'bg-info-fg text-white border-info-fg',
};
function AttendanceButtons({ circleId, date, studentId, current, disabled }: { circleId: string; date: string; studentId: string; current: AttendanceStatus | null; disabled: boolean }) {
  const { busy, error, done, ready, run } = useAction();
  return (
    <div className="flex flex-col items-end gap-1">
      <div className="inline-flex overflow-hidden rounded-xl border-[1.5px] border-line bg-white" role="group" aria-label="حضور الطالب">
        {(Object.keys(ATTENDANCE_AR) as AttendanceStatus[]).map((s) => (
          <button
            key={s}
            type="button"
            aria-pressed={current === s}
            disabled={busy || !ready || disabled}
            onClick={() => run(() => rpc('record_student_attendance', { p_circle: circleId, p_work_date: date, p_items: [{ student_id: studentId, status: s }] }), { success: 'تم تسجيل الحضور ✓' })}
            className={`h-11 border-s border-line px-3.5 text-sm font-bold transition first:border-s-0 disabled:opacity-60 ${current === s ? ATT_STYLE[s] : 'text-ink-muted hover:bg-navy-50'}`}
          >
            {ATTENDANCE_AR[s]}
          </button>
        ))}
      </div>
      {error ? <span role="alert" className="text-xs text-bad-fg">{error}</span> : done ? <span role="status" className="text-xs font-bold text-ok-fg">{done}</span> : null}
    </div>
  );
}

export function JuzConfirm({ studentId, excess }: { studentId: string; excess: number }) {
  const { busy, error, done, ready, run } = useAction();
  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const raw = String(new FormData(e.currentTarget).get('carry') ?? '0');
    const q = raw.trim() === '' || Number(raw) === 0 ? 0 : pagesToQuarters(raw);
    if (q === null) return;
    await run(() => rpc('confirm_juz_completion', { p_student: studentId, p_carry_quarters: q }), { success: 'تم تأكيد إتمام الجزء ✓' });
  }
  return (
    <form method="post" onSubmit={onSubmit} className="mb-3 space-y-2 rounded-lg border border-gold/40 bg-gold-soft p-3 text-sm">
      <p className="font-medium text-gold-700">
        {excess > 0
          ? `أتمّ الطالب الجزء وزاد عليه ${formatQuarters(excess)}. أكّد إتمام الجزء، واكتب كم من هذه الزيادة يُحسب للجزء التالي.`
          : 'أتمّ الطالب الجزء. أكّد إتمامه لينتقل إلى الجزء التالي.'}
      </p>
      <div className="flex flex-wrap items-end gap-2">
        <Field label="كم صفحة من الزيادة تُحسب للجزء التالي؟" htmlFor={`carry-${studentId}`} hint="اتركه 0 إن لم تُرِد احتساب شيء. لا يزيد على الزيادة.">
          <input id={`carry-${studentId}`} name="carry" defaultValue="0" inputMode="decimal" className={`${inputCls} w-32`} dir="ltr" />
        </Field>
        <button type="submit" className={btnPrimary} disabled={busy || !ready}>
          {busy ? '…' : 'تأكيد إتمام الجزء'}
        </button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </form>
  );
}

export function WorkRow({ w }: { w: WorkRecord }) {
  const [mode, setMode] = useState<'view' | 'edit' | 'void'>('view');
  const { busy, error, done, ready, run } = useAction();

  async function onEdit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const q = pagesToQuarters(String(f.get('pages')));
    if (q === null) return;
    const ok = await run(() => rpc('update_work', { p_work: w.id, p_expected_version: w.version, p_quarters: q, p_note: String(f.get('note') ?? '') }), { success: 'تم حفظ التعديل ✓' });
    if (ok !== null) setMode('view');
  }
  async function onVoid(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const reason = String(new FormData(e.currentTarget).get('reason') ?? '');
    const ok = await run(() => rpc('void_work', { p_work: w.id, p_reason: reason, p_expected_version: w.version }));
    if (ok !== null) setMode('view');
  }

  return (
    <li className="py-2">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <span>
          <Badge tone={KIND_TONE[w.kind]}>{KIND_AR[w.kind]}</Badge> {w.kind === 'reading' && w.start_idx ? `من صفحة ${w.start_idx} إلى ${w.end_idx}` : formatQuarters(w.quarters)}
          {w.fulfills_id ? <span className="text-xs text-ink-muted"> (إنجاز واجب)</span> : null}
          {w.note ? <span className="text-ink-muted">: {w.note}</span> : null}
        </span>
        {mode === 'view' ? (
          <span className="flex gap-1.5">
            <button type="button" className={btnGhost} disabled={!ready} onClick={() => setMode('edit')}>
              تعديل
            </button>
            <button type="button" className={btnGhost} disabled={!ready} onClick={() => setMode('void')}>
              إلغاء
            </button>
          </span>
        ) : null}
      </div>
      {mode === 'edit' ? (
        <form method="post" onSubmit={onEdit} className="mt-2 flex flex-wrap items-end gap-2">
          <Field label="المقدار (صفحات)" htmlFor={`e-${w.id}`}>
            <input id={`e-${w.id}`} name="pages" defaultValue={String(w.quarters / 4)} inputMode="decimal" className={`${inputCls} w-28`} dir="ltr" />
          </Field>
          <Field label="ملاحظة" htmlFor={`en-${w.id}`}>
            <input id={`en-${w.id}`} name="note" defaultValue={w.note ?? ''} maxLength={1000} className={`${inputCls} w-56`} />
          </Field>
          <button type="submit" className={btnPrimary} disabled={busy || !ready}>
            حفظ
          </button>
          <button type="button" className={btnGhost} onClick={() => setMode('view')}>
            إلغاء التعديل
          </button>
        </form>
      ) : null}
      {mode === 'void' ? (
        <form method="post" onSubmit={onVoid} className="mt-2 flex flex-wrap items-end gap-2">
          <Field label="سبب الإلغاء" htmlFor={`v-${w.id}`}>
            <input id={`v-${w.id}`} name="reason" required minLength={3} maxLength={500} className={`${inputCls} w-64`} />
          </Field>
          <button type="submit" className="rounded-lg border border-bad-bd bg-white px-3 py-1.5 text-sm text-bad-fg hover:bg-bad-bg" disabled={busy || !ready}>
            تأكيد الإلغاء
          </button>
          <button type="button" className={btnGhost} onClick={() => setMode('view')}>
            تراجع
          </button>
        </form>
      ) : null}
      {error ? (
        <div className="mt-2">
          <Notice kind="error">{error}</Notice>
        </div>
      ) : done ? (
        <p role="status" className="mt-1 text-xs font-bold text-ok-fg">{done}</p>
      ) : null}
    </li>
  );
}

function AddWork({ circleId, date, student }: { circleId: string; date: string; student: DayStudent }) {
  const { busy, error, done, ready, run } = useAction();
  const [kind, setKind] = useState<WorkRecord['kind']>('new_memorization');
  const [pages, setPages] = useState('');
  const [localError, setLocalError] = useState<string | null>(null);

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget;
    const f = new FormData(form);
    const q = pagesToQuarters(pages);
    if (q === null) return setLocalError('المقدار رقم موجب، الكسور مقبولة (مثل 0.25 أو 0.5 أو 1 أو 2.75)');
    setLocalError(null);
    const fulfills = String(f.get('fulfills') ?? '');
    const ok = await run(() =>
      rpc('create_work', {
        p_student: student.student_id,
        p_circle: circleId,
        p_kind: kind,
        p_quarters: q,
        p_work_date: date,
        p_note: String(f.get('note') ?? '') || null,
        p_fulfills: kind === 'new_memorization' && fulfills ? fulfills : null,
        p_client_op_id: crypto.randomUUID(),
      }),
      { success: `تم تسجيل ${KIND_AR[kind]} ✓` },
    );
    if (ok !== null) {
      setPages('');
      form.reset();
    }
  }

  const sid = student.student_id;
  return (
    <form method="post" onSubmit={onSubmit} className="space-y-3 rounded-lg border border-line bg-navy-50/60 p-3" noValidate>
      <div>
        <div className="mb-1.5 text-sm font-bold text-ink-muted">ماذا تسجّل؟</div>
        <div className="grid grid-cols-3 gap-2" role="group" aria-label="نوع العمل">
          {(['new_memorization', 'review', 'new_assignment'] as const).map((k) => (
            <button key={k} type="button" aria-pressed={kind === k} onClick={() => setKind(k)} className={`${chipCls} !h-11 !px-2 ${kind === k ? chipOn : chipOff}`}>
              {KIND_AR[k]}
            </button>
          ))}
        </div>
      </div>
      <div>
        <div className="mb-1.5 text-sm font-bold text-ink-muted">كم صفحة؟ اختر، أو اكتب رقماً آخر</div>
        <div className="flex flex-wrap items-center gap-2">
          {QUICK.map((q) => (
            <button key={q} type="button" aria-pressed={pages === String(q / 4)} className={`${chipCls} ${pages === String(q / 4) ? chipOn : chipOff}`} onClick={() => setPages(String(q / 4))}>
              {formatQuarters(q)}
            </button>
          ))}
          <label className="sr-only" htmlFor={`p-${sid}`}>
            عدد الصفحات
          </label>
          <input id={`p-${sid}`} value={pages} onChange={(e) => setPages(e.target.value)} inputMode="decimal" className={`${inputCls} !h-10 !w-28`} dir="ltr" placeholder="رقم آخر" />
        </div>
      </div>
      {kind === 'new_memorization' && student.open_assignments.length ? (
        <Field label="هذا إنجاز لواجب (اختياري)" htmlFor={`f-${sid}`}>
          <select id={`f-${sid}`} name="fulfills" defaultValue="" className={inputCls}>
            <option value="">ليس إنجازاً لواجب</option>
            {student.open_assignments.map((a) => (
              <option key={a.id} value={a.id}>
                واجب {a.work_date}: {formatQuarters(a.quarters)}
                {a.note ? ` (${a.note})` : ''}
              </option>
            ))}
          </select>
        </Field>
      ) : null}
      <Field label="ملاحظة (اختيارية)" htmlFor={`n-${sid}`}>
        <input id={`n-${sid}`} name="note" maxLength={1000} className={inputCls} />
      </Field>
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" className={btnPrimary} disabled={busy || !ready}>
          {busy ? 'جارٍ الحفظ…' : 'تسجيل'}
        </button>
        {localError ? <Notice kind="error">{localError}</Notice> : null}
        {error ? <Notice kind="error">{error}</Notice> : null}
        {!localError && !error && done ? <Notice kind="success">{done}</Notice> : null}
      </div>
    </form>
  );
}

/** برنامج يُسجَّل بكتاب أو بصفحات حرة (لا بالقرآن) */
export const isProgramWork = (s: Pick<DayStudent, 'program' | 'program_info'>) =>
  s.program_info ? s.program_info.measure !== 'quran' : s.program === 'arabic_reading' || s.program === 'tathbeet';
export const isBook = (s: Pick<DayStudent, 'program' | 'program_info'>) => (s.program_info ? s.program_info.measure === 'book' : s.program === 'arabic_reading');
const bookPages = (s: Pick<DayStudent, 'program' | 'program_info'>) => s.program_info?.book_pages ?? 42;
const programLabel = (s: DayStudent) =>
  isBook(s) ? `${s.program_info?.name ?? 'قراءة عربية'} · كتاب «${s.program_info?.book_title ?? 'القراءة العربية'}» من ${bookPages(s)} صفحة` : (s.program_info?.name ?? 'تثبيت القرآن الكريم');

/** تقدم القراءة العربية (من 42 صفحة) أو التثبيت (نسبة من 604 صفحة) */
export function ProgramBar({ student }: { student: DayStudent }) {
  const pp = student.program_progress;
  const reading = isBook(student);
  const done = pp?.pages_done ?? 0;
  const total = pp?.total_pages ?? (reading ? bookPages(student) : 604);
  const pct = Math.min(100, Number(pp?.percent ?? 0));
  return (
    <div className={`mb-4 rounded-xl border p-3 ${pp?.completed_at ? 'border-gold/50 bg-gold-50' : 'border-line bg-navy-50/50'}`}>
      <div className="mb-1.5 flex items-center justify-between text-xs font-bold">
        <span className="text-primary-container">{reading ? 'إنجاز الكتاب' : 'التثبيت من القرآن'}</span>
        <span className="tabular-nums text-ink-muted">
          {Math.round(done * 100) / 100} من {total} صفحة ({pct}%)
          {reading && pp?.last_page ? ` · آخر صفحة ${pp.last_page}` : ''}
          {pp?.completed_at ? ' · أتمّ' : ''}
        </span>
      </div>
      <div className="h-2 overflow-hidden rounded-full bg-white" role="progressbar" aria-valuenow={pct} aria-valuemin={0} aria-valuemax={100} aria-label="تقدم البرنامج">
        <div className={`h-full rounded-full ${pp?.completed_at ? 'bg-gold-gradient' : 'bg-primary-container'}`} style={{ width: `${pct}%` }} />
      </div>
    </div>
  );
}

/** إدخال القراءة العربية (من صفحة إلى صفحة) أو التثبيت (صفحات بكسور حرة) */
export function AddProgramWork({ circleId, date, student }: { circleId: string; date: string; student: DayStudent }) {
  const { busy, error, done, ready, run } = useAction();
  const reading = isBook(student);
  const max = bookPages(student);
  const last = student.program_progress?.last_page ?? 0;
  // الصفحة التالية لآخر ما قرأه تُملأ تلقائياً (D106)، وللمعلم تغييرها
  const suggested = last >= 1 && last < max ? String(last + 1) : '';
  const [from, setFrom] = useState(suggested);
  const [to, setTo] = useState('');
  const [pages, setPages] = useState('');
  const [localError, setLocalError] = useState<string | null>(null);
  const sid = student.student_id;

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const note = String(new FormData(e.currentTarget).get('note') ?? '') || null;
    setLocalError(null);
    if (reading) {
      const a = Number(from);
      const b = Number(to || from);
      if (!Number.isInteger(a) || !Number.isInteger(b) || a < 1 || b > max || b < a) return setLocalError(`الصفحات من 1 إلى ${max}، ونهاية الجلسة لا تسبق بدايتها`);
      const ok = await run(() =>
        rpc('create_work', { p_student: sid, p_circle: circleId, p_kind: 'reading', p_quarters: (b - a + 1) * 4, p_work_date: date, p_start_idx: a, p_end_idx: b, p_note: note, p_client_op_id: crypto.randomUUID() }),
        { success: 'تم تسجيل القراءة ✓' },
      );
      if (ok !== null) { setFrom(b < max ? String(b + 1) : ''); setTo(''); }
    } else {
      const q = pagesToQuarters(pages);
      if (q === null) return setLocalError('المقدار رقم موجب، الكسور مقبولة (مثل 0.5 أو 1.3 أو 3)');
      const ok = await run(() => rpc('create_work', { p_student: sid, p_circle: circleId, p_kind: 'tathbeet', p_quarters: q, p_work_date: date, p_note: note, p_client_op_id: crypto.randomUUID() }), { success: 'تم تسجيل التثبيت ✓' });
      if (ok !== null) setPages('');
    }
  }

  return (
    <form method="post" onSubmit={onSubmit} className="space-y-3 rounded-lg border border-line bg-navy-50/60 p-3" noValidate>
      {reading ? (
        <div className="grid gap-3 sm:grid-cols-[minmax(0,10rem)_minmax(0,10rem)]">
          <Field label="من صفحة" htmlFor={`rf-${sid}`} hint={last ? `آخر صفحة سُجّلت: ${last}، والبداية مقترحة بعدها وتُغيَّر` : undefined}>
            <input id={`rf-${sid}`} value={from} onChange={(e) => setFrom(e.target.value)} inputMode="numeric" className={inputCls} dir="ltr" placeholder={String(Math.min(max, last + 1))} />
          </Field>
          <Field label="إلى صفحة" htmlFor={`rt-${sid}`}>
            <input id={`rt-${sid}`} value={to} onChange={(e) => setTo(e.target.value)} inputMode="numeric" className={inputCls} dir="ltr" />
          </Field>
        </div>
      ) : (
        <Field label="المقدار (صفحات، الكسور مقبولة)" htmlFor={`tp-${sid}`}>
          <input id={`tp-${sid}`} value={pages} onChange={(e) => setPages(e.target.value)} inputMode="decimal" className={`${inputCls} max-w-48`} dir="ltr" placeholder="0.5" />
        </Field>
      )}
      {!reading ? (
        <div className="flex flex-wrap gap-2">
          {QUICK.map((q) => (
            <button key={q} type="button" aria-pressed={pages === String(q / 4)} className={`${chipCls} ${pages === String(q / 4) ? chipOn : chipOff}`} onClick={() => setPages(String(q / 4))}>{formatQuarters(q)}</button>
          ))}
        </div>
      ) : null}
      <Field label="ملاحظة (اختياري)" htmlFor={`pn-${sid}`}>
        <input id={`pn-${sid}`} name="note" className={inputCls} maxLength={1000} />
      </Field>
      <button type="submit" className={btnPrimary} disabled={busy || !ready}>{busy ? '…' : 'تسجيل'}</button>
      {localError ? <Notice kind="error">{localError}</Notice> : null}
      {error ? <Notice kind="error">{error}</Notice> : null}
      {!localError && !error && done ? <Notice kind="success">{done}</Notice> : null}
    </form>
  );
}
