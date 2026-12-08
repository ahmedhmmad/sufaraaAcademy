'use client';

import { useEffect, useState, type FormEvent } from 'react';
import { Badge, btnGhost, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { formatQuarters, pagesToQuarters } from '@/lib/quarters';
import { useAction } from '@/lib/use-action';
import { parseReadingRange, suggestedFromPage } from '@/lib/reading-pages';
import { EMPTY_POS, formatRange, isEmptyPos, parsePos, posAfterInDirection, suggestQuarters, type PosInput } from '@/lib/quran';
import { PosFields } from '../../../today/PosFields';
import { findOverlap, overlapWarning } from '@/lib/work-overlap';
import { hasActivity, StudentActivity } from './Activity';
import { AttendanceBlockedNote, EnrollmentStateBadge, EnrollmentStateButton } from '@/components/EnrollmentState';
import { attendanceBlocked } from '@/lib/enrollment-state';
import { useWeek, type WeeklyRecord } from '@/components/WeeklyAttendance';
import { ofProgram } from '@/lib/program-filter';

export interface WorkRecord {
  id: string;
  kind: 'new_memorization' | 'review' | 'new_assignment' | 'reading' | 'tathbeet';
  quarters: number;
  note: string | null;
  version: number;
  fulfills_id: string | null;
  start_idx: number | null;
  end_idx: number | null;
  /** برنامج العمل (spec/106)؛ null = تحفيظ */
  program?: string | null;
}
/** حضور الطالب حالتان (D185): المتأخر والمعذور القديمان حُوِّلا إلى حاضر */
export type AttendanceStatus = 'present' | 'absent';
export const ATTENDANCE_AR: Record<AttendanceStatus, string> = { present: 'حاضر', absent: 'غائب' };

export interface DayStudent {
  student_id: string;
  name: string;
  /** D243: حالة التسجيل (list_circle_day) */
  enrollment_id?: string | null;
  attendance_state?: string | null;
  pause_reason?: string | null;
  expected_return?: string | null;
  progress: {
    current_juz: number;
    quarters_in_current_juz: number;
    juz_limit_quarters: number;
    juz_completion_pending: boolean;
    total_new_quarters: number;
    /** اتجاه الحفظ ونقطة البداية (D78، D161) */
    direction?: 'asc' | 'desc';
    start_juz?: number;
  } | null;
  program: string | null;
  /** برنامج الطالب من «برامج التحفيظ» (D128): اسمه وطريقة قياسه وكتابه */
  program_info?: { name: string; measure: 'quran' | 'book' | 'pages'; book_title: string | null; book_pages: number | null } | null;
  program_progress: { pages_done: number; total_pages: number; percent: number; last_page: number | null; sessions: number; completed_at: string | null } | null;
  /** missed: «لم يحفظ» و«لم يراجع» لطالب حاضر (D185) */
  attendance: { status: AttendanceStatus; note: string | null; missed?: ('new_memorization' | 'review')[]; activity?: string | null } | null;
  /** الرصد الأسبوعي (spec/101): حضور الأسبوع المنتهي بتاريخ الكشف */
  weekly?: WeeklyRecord | null;
  work: WorkRecord[];
  open_assignments: { id: string; work_date: string; quarters: number; note: string | null }[];
}

const KIND_AR: Record<WorkRecord['kind'], string> = { new_memorization: 'حفظ جديد', review: 'مراجعة', new_assignment: 'واجب جديد', reading: 'قراءة', tathbeet: 'تثبيت' };
const KIND_TONE = { new_memorization: 'green', review: 'navy', new_assignment: 'gold', reading: 'navy', tathbeet: 'gold' } as const;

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
          <AttendanceButtons circleId={circleId} date={date} studentId={student.student_id} current={student.attendance?.status ?? null} disabled={disabled || attendanceBlocked(student)} />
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
            <EnrollmentStateBadge s={student} />
            <p className="text-xs text-ink-muted tabular-nums">{isProg ? programLabel(student) : `الجزء ${p?.current_juz ?? 1} · إجمالي الحفظ ${formatQuarters(p?.total_new_quarters ?? 0)}`}</p>
          </div>
        </div>
        <AttendanceButtons circleId={circleId} date={date} studentId={student.student_id} current={student.attendance?.status ?? null} disabled={disabled || attendanceBlocked(student)} />
      </div>
      {/* D243: حالة التسجيل في لوحة طالب البرنامج أيضاً */}
      {student.enrollment_id ? (
        <div className="mb-4">
          <EnrollmentStateButton key={student.student_id} enrollmentId={student.enrollment_id} current={student} studentName={student.name} />
          <AttendanceBlockedNote s={student} />
        </div>
      ) : null}
      {/* D246: نشاط الطالب بدل الحفظ والمراجعة */}
      <div className="mb-4"><StudentActivity key={student.student_id + (student.attendance?.activity ?? '')} circleId={circleId} date={date} student={student} disabled={disabled} /></div>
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

      {!disabled && isProg && !hasActivity(student) ? <AddProgramWork circleId={circleId} date={date} student={student} /> : null}
    </Card>
  );
}

/** حضور الطالب في اليوم: مفتاح مقطّع بحالتين (D185) بألوان الحالات (DESIGN.md). لا يمنع تسجيل أعماله. */
const ATT_STYLE: Record<AttendanceStatus, string> = {
  present: 'bg-ok-fg text-white border-ok-fg',
  absent: 'bg-bad-fg text-white border-bad-fg',
};
function AttendanceButtons({ circleId, date, studentId, current, disabled }: { circleId: string; date: string; studentId: string; current: AttendanceStatus | null; disabled: boolean }) {
  const { busy, error, done, ready, run } = useAction();
  // الرصد الأسبوعي: الحضور بعدد الأيام في مربع الأسبوع أعلى اللوحة، لا حاضر/غائب لليوم
  if (useWeek()) return null;
  return (
    <div className="flex flex-col items-end gap-1">
      <div className="inline-flex overflow-hidden rounded-xl border-[1.5px] border-line bg-white" role="group" aria-label="حضور الطالب">
        {(Object.keys(ATTENDANCE_AR) as AttendanceStatus[]).map((s) => (
          <button
            key={s}
            type="button"
            aria-pressed={current === s}
            disabled={busy || !ready || disabled}
            onClick={() => run(() => rpc('record_student_attendance', { p_circle: circleId, p_work_date: date, p_items: [{ student_id: studentId, status: s, activity: null }] }), { success: 'تم تسجيل الحضور ✓' })}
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
          <Badge tone={KIND_TONE[w.kind]}>{KIND_AR[w.kind]}</Badge> {w.kind === 'reading' && w.start_idx ? `من صفحة ${w.start_idx} إلى ${w.end_idx}` : `${formatQuarters(w.quarters)}${w.kind === 'tathbeet' && w.start_idx != null && w.end_idx != null ? ` · ${formatRange(w.start_idx, w.end_idx)}` : ''}`}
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


/** برنامج يُسجَّل بكتاب أو تثبيتاً (لا حفظاً ومراجعة) */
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

/** إدخال القراءة العربية (من صفحة إلى صفحة) أو التثبيت (من سورة/آية إلى سورة/آية كالحفظ، فرع مستقل: D230) */
export function AddProgramWork({ circleId, date, student }: { circleId: string; date: string; student: DayStudent }) {
  const { busy, error, done, ready, run } = useAction();
  const reading = isBook(student);
  const max = bookPages(student);
  const last = student.program_progress?.last_page ?? 0;
  // الصفحة التالية لآخر ما قرأه تُملأ تلقائياً، و1 لمن لم يبدأ (D106)، وللمعلم تغييرها
  const suggested = suggestedFromPage(last, max);
  const [from, setFrom] = useState(suggested);
  const [to, setTo] = useState('');
  const [pages, setPages] = useState('');
  const [pos, setPos] = useState<PosInput>(EMPTY_POS);
  const [autoPages, setAutoPages] = useState('');
  const [localError, setLocalError] = useState<string | null>(null);
  const sid = student.student_id;
  const direction = student.progress?.direction;
  // التثبيت يبدأ افتراضياً من الآية التي تلي نهاية آخر تثبيت للطالب (اليوم أو السابق)، كالحفظ (D230)
  const program = student.program ?? 'hifz';
  const todayEnd = ofProgram(student.work, program).filter((w) => w.kind === 'tathbeet' && w.end_idx != null).map((w) => w.end_idx as number);
  const todayLast = todayEnd.length ? Math.max(...todayEnd) : null;
  useEffect(() => {
    if (reading) return;
    if (todayLast != null) { setPos((p) => (isEmptyPos(p) ? posAfterInDirection(todayLast, direction) : p)); return; }
    let live = true;
    void rpc<{ items: { kind: string; end_idx: number | null }[] }>('list_student_work', { p_student: sid, p_limit: 30, p_program: program }).then((r) => {
      const end = r.ok ? r.data.items.find((w) => w.kind === 'tathbeet' && w.end_idx != null)?.end_idx ?? null : null;
      if (live && end != null) setPos((p) => (isEmptyPos(p) ? posAfterInDirection(end, direction) : p));
    });
    return () => { live = false; };
  }, [reading, sid, todayLast, direction, program]);

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const note = String(new FormData(e.currentTarget).get('note') ?? '') || null;
    setLocalError(null);
    if (reading) {
      // البداية الفارغة تأخذ المقترحة الظاهرة للمعلم، والأرقام العربية مقبولة
      const range = parseReadingRange(from, to, last, max);
      if (!range.ok) return setLocalError(range.error);
      const { start: a, end: b } = range;
      const ok = await run(() =>
        rpc('create_work', { p_student: sid, p_circle: circleId, p_kind: 'reading', p_quarters: (b - a + 1) * 4, p_work_date: date, p_start_idx: a, p_end_idx: b, p_note: note, p_client_op_id: crypto.randomUUID() }),
        { success: 'تم تسجيل القراءة ✓' },
      );
      if (ok !== null) { setFrom(b < max ? String(b + 1) : ''); setTo(''); }
    } else {
      // النطاق من سورة/آية إلى سورة/آية لازم كالحفظ (D230)، والمقدار يُقترح منه
      const r = parsePos(pos);
      if ('error' in r) return setLocalError(`التثبيت: ${r.error}`);
      const { start, end } = r;
      const q = pagesToQuarters(pages);
      if (q === null) return setLocalError('المقدار رقم موجب، الكسور مقبولة (مثل 0.5 أو 1.3 أو 3)');
      // تداخل مع تثبيت سابق (البقرة 1–25 بعد 1–20): قد يكون مقصوداً، فيؤكده المعلم
      const past = await rpc<{ items: { kind: string; start_idx: number | null; end_idx: number | null; work_date: string }[] }>('list_student_work', { p_student: sid, p_limit: 30, p_program: program });
      const hit = past.ok ? findOverlap('tathbeet', start, end, past.data.items.map((w) => ({ kind: w.kind, start: w.start_idx, end: w.end_idx, date: w.work_date }))) : null;
      if (hit && !window.confirm(overlapWarning('التثبيت', start, end, hit))) return;
      const ok = await run(() => rpc('create_work', { p_student: sid, p_circle: circleId, p_kind: 'tathbeet', p_quarters: q, p_start_idx: start, p_end_idx: end, p_work_date: date, p_note: note, p_client_op_id: crypto.randomUUID() }), { success: 'تم تسجيل التثبيت ✓' });
      if (ok !== null) { setPages(''); setPos(posAfterInDirection(end, direction)); setAutoPages(''); }
    }
  }

  // عند اكتمال النطاق يُقترح عدد الصفحات من الآيات (ما لم يكتبه المعلم بنفسه)، كالحفظ والمراجعة
  function onPos(v: PosInput) {
    setPos(v);
    const r = parsePos(v);
    if (!('error' in r)) {
      const q = suggestQuarters(r.start, r.end);
      if (q !== null && (pages.trim() === '' || pages === autoPages)) {
        setPages(String(q / 4));
        setAutoPages(String(q / 4));
      }
    }
  }

  return (
    <form method="post" onSubmit={onSubmit} className="space-y-3 rounded-lg border border-line bg-navy-50/60 p-3" noValidate>
      {reading ? (
        <div className="grid gap-3 sm:grid-cols-[minmax(0,10rem)_minmax(0,10rem)]">
          <Field label="من صفحة" htmlFor={`rf-${sid}`} hint={last ? `آخر صفحة سُجّلت: ${last}، والبداية مقترحة بعدها وتُغيَّر` : undefined}>
            <input id={`rf-${sid}`} value={from} onChange={(e) => setFrom(e.target.value)} inputMode="numeric" className={inputCls} dir="ltr" placeholder={suggested} />
          </Field>
          <Field label="إلى صفحة" htmlFor={`rt-${sid}`}>
            <input id={`rt-${sid}`} value={to} onChange={(e) => setTo(e.target.value)} inputMode="numeric" className={inputCls} dir="ltr" />
          </Field>
        </div>
      ) : (
        <div>
          <p className="text-sm font-bold text-primary-container">التثبيت <span className="text-xs font-normal text-ink-muted">(من سورة/آية إلى سورة/آية، ويمتد إلى سورة أخرى)</span></p>
          <PosFields idp={`tt-${sid}`} value={pos} disabled={false} onChange={onPos} direction={direction} />
          <Field label="عدد الصفحات (الكسور مقبولة)" htmlFor={`tp-${sid}`}>
            <input id={`tp-${sid}`} value={pages} onChange={(e) => { setPages(e.target.value); setAutoPages(''); }} inputMode="decimal" className={`${inputCls} mt-1.5 max-w-48`} dir="ltr" placeholder="0.5" />
          </Field>
        </div>
      )}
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
