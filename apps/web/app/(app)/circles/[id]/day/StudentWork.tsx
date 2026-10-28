'use client';

import { useState, type FormEvent } from 'react';
import { Badge, btnGhost, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { formatQuarters, pagesToQuarters } from '@/lib/quarters';
import { useAction } from '@/lib/use-action';

export interface WorkRecord {
  id: string;
  kind: 'new_memorization' | 'review' | 'new_assignment';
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
  attendance: { status: AttendanceStatus; note: string | null } | null;
  work: WorkRecord[];
  open_assignments: { id: string; work_date: string; quarters: number; note: string | null }[];
}

const KIND_AR: Record<WorkRecord['kind'], string> = { new_memorization: 'حفظ جديد', review: 'مراجعة', new_assignment: 'واجب جديد' };
const KIND_TONE = { new_memorization: 'green', review: 'navy', new_assignment: 'gold' } as const;
const QUICK = [1, 2, 3, 4, 8];

export function StudentWork({
  circleId,
  date,
  student,
  canConfirmJuz,
  disabled,
}: {
  circleId: string;
  date: string;
  student: DayStudent;
  canConfirmJuz: boolean;
  disabled: boolean;
}) {
  const p = student.progress;
  const limit = p?.juz_limit_quarters ?? 80;
  const inJuz = p?.quarters_in_current_juz ?? 0;
  const pct = Math.min(100, Math.round((inJuz / limit) * 100));

  return (
    <Card>
      <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
        <div className="flex min-w-0 items-center gap-3">
          <span className="flex h-12 w-12 shrink-0 items-center justify-center rounded-2xl ui-avatar bg-navy-gradient text-xl font-extrabold text-gold-300" aria-hidden="true">
            {student.name.trim().charAt(0)}
          </span>
          <div className="min-w-0">
            <h2 className="truncate text-lg font-extrabold text-primary-container">{student.name}</h2>
            <p className="text-xs text-ink-muted tabular-nums">الجزء {p?.current_juz ?? 1} · إجمالي الحفظ {formatQuarters(p?.total_new_quarters ?? 0)}</p>
          </div>
        </div>
        <AttendanceButtons circleId={circleId} date={date} studentId={student.student_id} current={student.attendance?.status ?? null} disabled={disabled} />
      </div>
      <div className={`mb-4 rounded-xl border p-3 ${p?.juz_completion_pending ? 'border-gold/50 bg-gold-50' : 'border-line bg-navy-50/50'}`}>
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
        <ul className="mb-3 divide-y divide-slate-100 text-sm">
          {student.work.map((w) => (
            <WorkRow key={w.id} w={w} />
          ))}
        </ul>
      ) : (
        <p className="mb-3 text-sm text-slate-500">لا أعمال مسجَّلة لهذا الطالب في هذا اليوم.</p>
      )}

      {!disabled ? <AddWork circleId={circleId} date={date} student={student} /> : null}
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
  const { busy, error, ready, run } = useAction();
  return (
    <div className="flex flex-col items-end gap-1">
      <div className="inline-flex overflow-hidden rounded-xl border-[1.5px] border-line bg-white" role="group" aria-label="حضور الطالب">
        {(Object.keys(ATTENDANCE_AR) as AttendanceStatus[]).map((s) => (
          <button
            key={s}
            type="button"
            aria-pressed={current === s}
            disabled={busy || !ready || disabled}
            onClick={() => run(() => rpc('record_student_attendance', { p_circle: circleId, p_work_date: date, p_items: [{ student_id: studentId, status: s }] }))}
            className={`h-9 border-s border-line px-3.5 text-sm font-bold transition first:border-s-0 disabled:opacity-60 ${current === s ? ATT_STYLE[s] : 'text-ink-muted hover:bg-navy-50'}`}
          >
            {ATTENDANCE_AR[s]}
          </button>
        ))}
      </div>
      {error ? <span role="alert" className="text-xs text-bad-fg">{error}</span> : null}
    </div>
  );
}

function JuzConfirm({ studentId, excess }: { studentId: string; excess: number }) {
  const { busy, error, ready, run } = useAction();
  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const raw = String(new FormData(e.currentTarget).get('carry') ?? '0');
    const q = raw.trim() === '' || Number(raw) === 0 ? 0 : pagesToQuarters(raw);
    if (q === null) return;
    await run(() => rpc('confirm_juz_completion', { p_student: studentId, p_carry_quarters: q }));
  }
  return (
    <form method="post" onSubmit={onSubmit} className="mb-3 space-y-2 rounded-lg border border-gold/40 bg-gold-soft p-3 text-sm">
      <p className="font-medium text-amber-900">
        {excess > 0
          ? `بلغ الطالب حد الجزء بفائض ${formatQuarters(excess)}. أكّد إتمام الجزء، وحدّد ما يُضاف من الفائض إلى الجزء التالي.`
          : 'بلغ الطالب حد الجزء تماماً. أكّد إتمام الجزء للانتقال إلى الجزء التالي.'}
      </p>
      <div className="flex flex-wrap items-end gap-2">
        <Field label="يُرحَّل إلى الجزء التالي (صفحات)" htmlFor={`carry-${studentId}`} hint="اتركه 0 إن لم يُرحَّل شيء. لا يتجاوز الفائض.">
          <input id={`carry-${studentId}`} name="carry" defaultValue="0" inputMode="decimal" className={`${inputCls} w-32`} dir="ltr" />
        </Field>
        <button type="submit" className={btnPrimary} disabled={busy || !ready}>
          {busy ? '…' : 'تأكيد إتمام الجزء'}
        </button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </form>
  );
}

function WorkRow({ w }: { w: WorkRecord }) {
  const [mode, setMode] = useState<'view' | 'edit' | 'void'>('view');
  const { busy, error, ready, run } = useAction();

  async function onEdit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const q = pagesToQuarters(String(f.get('pages')));
    if (q === null) return;
    const ok = await run(() => rpc('update_work', { p_work: w.id, p_expected_version: w.version, p_quarters: q, p_note: String(f.get('note') ?? '') }));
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
          <Badge tone={KIND_TONE[w.kind]}>{KIND_AR[w.kind]}</Badge> {formatQuarters(w.quarters)}
          {w.fulfills_id ? <span className="text-xs text-slate-500"> (إنجاز واجب)</span> : null}
          {w.note ? <span className="text-slate-500">: {w.note}</span> : null}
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
          <button type="submit" className="rounded-lg border border-red-300 bg-white px-3 py-1.5 text-sm text-red-700 hover:bg-red-50" disabled={busy || !ready}>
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
      ) : null}
    </li>
  );
}

function AddWork({ circleId, date, student }: { circleId: string; date: string; student: DayStudent }) {
  const { busy, error, ready, run } = useAction();
  const [kind, setKind] = useState<WorkRecord['kind']>('new_memorization');
  const [pages, setPages] = useState('');
  const [localError, setLocalError] = useState<string | null>(null);

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget;
    const f = new FormData(form);
    const q = pagesToQuarters(pages);
    if (q === null) return setLocalError('المقدار بمضاعفات ربع الصفحة (مثل 0.25 أو 0.5 أو 1 أو 2.75)');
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
    );
    if (ok !== null) {
      setPages('');
      form.reset();
    }
  }

  const sid = student.student_id;
  return (
    <form method="post" onSubmit={onSubmit} className="space-y-3 rounded-lg border border-slate-200 bg-slate-50/60 p-3" noValidate>
      <div className="flex flex-wrap items-end gap-3">
        <Field label="النوع" htmlFor={`k-${sid}`}>
          <select id={`k-${sid}`} value={kind} onChange={(e) => setKind(e.target.value as WorkRecord['kind'])} className={inputCls}>
            <option value="new_memorization">حفظ جديد</option>
            <option value="review">مراجعة</option>
            <option value="new_assignment">واجب جديد</option>
          </select>
        </Field>
        <Field label="المقدار (صفحات)" htmlFor={`p-${sid}`} hint="بمضاعفات ربع الصفحة">
          <input id={`p-${sid}`} value={pages} onChange={(e) => setPages(e.target.value)} inputMode="decimal" className={`${inputCls} w-28`} dir="ltr" placeholder="0.5" />
        </Field>
        <div className="flex flex-wrap gap-1 pb-5">
          {QUICK.map((q) => (
            <button key={q} type="button" className={btnGhost} onClick={() => setPages(String(q / 4))}>
              {formatQuarters(q)}
            </button>
          ))}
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
      </div>
    </form>
  );
}
