'use client';

import { useEffect, useState } from 'react';
import { btnGhost, btnGold, btnPrimary, Field, inputCls, Notice, Table, td } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { formatQuarters } from '@/lib/quarters';
import { rowIssues } from '@/lib/reports/circle-export';
import { useAction } from '@/lib/use-action';

export interface ReportData {
  report: { id: string; period: string; status: string; version: number; memorization_time: string | null; approved_at: string | null; lessons_done: string | null; meetings_count: number | null; reopen_reason: string | null; submitted_at: string | null; return_reason: string | null };
  suggested_meetings: number;
  circle: { id: string; name: string; type: string };
  center: { id: string; name: string } | null;
  teacher: string | null;
  rows: { student_id: string; name: string; new_quarters: number; review_quarters: number; attendance_days: number; completed_quran: boolean; teacher_notes: string | null }[];
  can_manage: boolean;
  month_ended: boolean;
  can_edit: boolean;
  can_submit: boolean;
  submitted_by_name: string | null;
}

function NoteCell({ reportId, row, editable, start }: { reportId: string; row: ReportData['rows'][number]; editable: boolean; start?: string }) {
  const { busy, error, ready, run } = useAction();
  // ملاحظة فارغة وله سجل سابق: يبدأ النطاق من الآية التالية لنهاية تقريره السابق، وللمعلم تغييره (D106)
  const [value, setValue] = useState(row.teacher_notes || (start ? `من ${start} إلى ` : ''));
  const [open, setOpen] = useState(false);
  if (!editable) return <span className="text-sm">{row.teacher_notes ?? '—'}</span>;
  if (!open)
    return (
      <button type="button" className={btnGhost} onClick={() => setOpen(true)}>
        {row.teacher_notes ? row.teacher_notes : start ? `إضافة ملاحظة (البداية المقترحة: ${start})` : 'إضافة ملاحظة'}
      </button>
    );
  return (
    <div className="flex flex-col gap-2">
      {start && !row.teacher_notes ? <p className="text-xs text-ink-muted">البداية مقترحة من تقريره السابق: {start}. اكتب نهاية النطاق بعد «إلى»، أو غيّر البداية.</p> : null}
      <textarea value={value} onChange={(e) => setValue(e.target.value)} rows={2} maxLength={1000} className="w-full rounded-xl border-[1.5px] border-line p-2 text-sm" />
      <div className="flex gap-2">
        <button
          type="button"
          className={btnPrimary}
          disabled={busy || !ready}
          onClick={() => run(() => rpc('set_monthly_report_note', { p_report: reportId, p_student: row.student_id, p_notes: value }), { success: 'حُفظت الملاحظة', onOk: () => setOpen(false) })}
        >
          حفظ
        </button>
        <button type="button" className={btnGhost} onClick={() => setOpen(false)}>
          إلغاء
        </button>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

/** ملخص الشهر على مستوى الحلقة (D108): الأنشطة والإنجازات وعدد اللقاءات، والنظام يقترح العدد من أيام الحضور المسجَّلة */
function SummaryCard({ report, editable, onDirty }: { report: ReportData; editable: boolean; onDirty: (dirty: boolean) => void }) {
  const { busy, error, ready, run } = useAction();
  const r = report.report;
  const [lessons, setLessons] = useState(r.lessons_done ?? '');
  const [meetings, setMeetings] = useState(r.meetings_count == null ? '' : String(r.meetings_count));
  const suggested = report.suggested_meetings;
  // ملخص كُتب ولم يُحفظ يمنع الإرسال، فلا يُقفل التقرير دونه
  const dirty = editable && (lessons.trim() !== (r.lessons_done ?? '').trim() || meetings !== (r.meetings_count == null ? '' : String(r.meetings_count)));
  useEffect(() => onDirty(dirty), [dirty, onDirty]);
  const save = () =>
    run(() => rpc('set_monthly_report_summary', { p_report: r.id, p_lessons: lessons, p_meetings: meetings === '' ? null : Number(meetings), p_expected: r.version }), { success: 'حُفظ ملخص الشهر' });
  if (!editable)
    return (
      <dl className="grid gap-3 rounded-xl bg-navy-50 p-4 text-sm sm:grid-cols-[1fr_auto]">
        <div><dt className="text-xs font-bold text-gold-700">الأنشطة والإنجازات خلال الشهر</dt><dd className="mt-0.5 whitespace-pre-line font-bold text-primary-container">{r.lessons_done ?? '—'}</dd></div>
        <div><dt className="text-xs font-bold text-gold-700">عدد اللقاءات</dt><dd className="mt-0.5 font-bold tabular-nums text-primary-container">{r.meetings_count ?? '—'}</dd></div>
      </dl>
    );
  return (
    <div className="space-y-3 rounded-xl bg-navy-50 p-4">
      <div className="grid gap-3 sm:grid-cols-[1fr_12rem]">
        <Field label="الأنشطة والإنجازات خلال الشهر" htmlFor="ms-lessons">
          <textarea id="ms-lessons" value={lessons} onChange={(e) => setLessons(e.target.value)} rows={2} maxLength={1000} className="w-full rounded-xl border-[1.5px] border-line bg-white p-2.5 text-sm" />
        </Field>
        <Field label="عدد اللقاءات" htmlFor="ms-meetings">
          <input id="ms-meetings" type="number" min={0} max={31} value={meetings} onChange={(e) => setMeetings(e.target.value)} className={inputCls} />
          {suggested > 0 && meetings !== String(suggested) ? (
            <button type="button" className="mt-1 text-xs font-bold text-primary-container hover:underline" onClick={() => setMeetings(String(suggested))}>
              اقبل الاقتراح ({suggested} لقاءً من أيام الحضور)
            </button>
          ) : null}
        </Field>
      </div>
      <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={save}>
        {busy ? '…' : 'حفظ ملخص الشهر'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}

export function ReportEditor({ report, starts = {} }: { report: ReportData; starts?: Record<string, string> }) {
  const { busy, error, done, ready, run } = useAction();
  const [reason, setReason] = useState('');
  const [why, setWhy] = useState('');
  const [dirty, setDirty] = useState(false);
  const submitted = report.report.status === 'draft' && !!report.report.submitted_at;
  const totals = report.rows.reduce(
    (t, r) => ({ n: t.n + r.new_quarters, v: t.v + r.review_quarters, c: t.c + (r.completed_quran ? 1 : 0) }),
    { n: 0, v: 0, c: 0 },
  );
  const editable = report.can_edit && report.report.status === 'draft';
  const problems = report.rows.map((r) => ({ name: r.name, issues: rowIssues(r.teacher_notes) })).filter((p) => p.issues.length);
  return (
    <div className="space-y-4">
      {report.report.status === 'draft' && !submitted && report.report.reopen_reason ? <Notice>أُلغي اعتماد التقرير: {report.report.reopen_reason}</Notice> : null}
      {report.report.status === 'draft' && report.report.return_reason ? <Notice kind="error">أُعيد التقرير إلى المعلم: {report.report.return_reason}</Notice> : null}
      {submitted ? (
        <Notice>
          أرسله {report.submitted_by_name ?? 'المعلم'} للاعتماد في {new Date(report.report.submitted_at!).toLocaleDateString('ar-EG', { day: 'numeric', month: 'long' })}
          {report.can_manage ? '. راجعه ثم اعتمده أو أعده بسبب.' : '، ولا يُعدَّل إلا إن أعاده المشرف.'}
        </Notice>
      ) : null}
      {/* D295: أرقام المسودة من وقت إعدادها، فيحدّثها من يسجّل قبل المراجعة */}
      {editable ? (
        <button
          type="button"
          className={btnGhost}
          disabled={busy || !ready}
          onClick={() => run(() => rpc('build_monthly_report', { p_circle: report.circle.id, p_period: report.report.period }), { success: 'حُدّثت الأرقام من السجلات' })}
        >
          تحديث الأرقام من السجلات
        </button>
      ) : null}
      <SummaryCard report={report} editable={editable} onDirty={setDirty} />
      <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
        <div className="rounded-xl bg-navy-50 p-3"><div className="text-xs text-ink-muted">الطلاب</div><b className="text-2xl tabular-nums">{report.rows.length}</b></div>
        <div className="rounded-xl bg-navy-50 p-3"><div className="text-xs text-ink-muted">الحفظ الجديد</div><b className="text-2xl tabular-nums">{formatQuarters(totals.n)}</b></div>
        <div className="rounded-xl bg-navy-50 p-3"><div className="text-xs text-ink-muted">المراجعة</div><b className="text-2xl tabular-nums">{formatQuarters(totals.v)}</b></div>
        <div className="rounded-xl bg-navy-50 p-3"><div className="text-xs text-ink-muted">أتم القرآن</div><b className="text-2xl tabular-nums">{totals.c}</b></div>
      </div>
      {problems.length ? (
        <Notice kind="error">
          <b>أخطاء في نطاق الحفظ المكتوب بالملاحظات، صحّحها ليظهر في خانتَي «من» و«إلى» في التقرير:</b>
          <ul className="mt-1 list-disc ps-5">
            {problems.map((p) => <li key={p.name}>{p.name}: {p.issues.join('، ')}</li>)}
          </ul>
          <p className="mt-1 text-xs">الصيغة الصحيحة: «من الفتح 24 إلى الأحقاف 5» (اسم السورة ثم رقم الآية)</p>
        </Notice>
      ) : null}
      {report.rows.length ? (
        <Table head={['الطالب', 'الحفظ الجديد', 'المراجعة', 'أيام الحضور', 'أتم القرآن', 'ملاحظات المعلم']}>
          {report.rows.map((r) => (
            <tr key={r.student_id}>
              <td className={`${td} font-bold text-primary-container`}>{r.name}</td>
              <td className={`${td} tabular-nums`}>{formatQuarters(r.new_quarters)}</td>
              <td className={`${td} tabular-nums`}>{formatQuarters(r.review_quarters)}</td>
              <td className={`${td} tabular-nums`}>{r.attendance_days}</td>
              <td className={td}>{r.completed_quran ? 'نعم' : 'لا'}</td>
              <td className={td}>
                <NoteCell reportId={report.report.id} row={r} editable={editable} start={starts[r.student_id]} />
              </td>
            </tr>
          ))}
        </Table>
      ) : (
        <p className="text-sm text-ink-muted">لا طلاب مسجَّلون في الحلقة خلال هذا الشهر.</p>
      )}
      {report.can_submit ? (
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            className={btnGold}
            disabled={busy || !ready || dirty || problems.length > 0 || !report.month_ended}
            onClick={() => run(() => rpc('submit_monthly_report', { p_report: report.report.id, p_expected: report.report.version }), { success: 'أُرسل التقرير للاعتماد' })}
          >
            {busy ? '…' : 'إرسال للاعتماد'}
          </button>
          <span className="text-xs text-ink-muted">
            {!report.month_ended ? 'يُرسل التقرير بعد نهاية الشهر.' : problems.length ? 'صحّح الأخطاء أعلاه قبل الإرسال.' : dirty ? 'احفظ ملخص الشهر أولاً.' : 'تُحدَّث الأرقام من السجلات، ويصل إشعار إلى من يعتمده، ثم يُقفل التقرير.'}
          </span>
        </div>
      ) : null}
      {report.can_manage && report.report.status === 'draft' ? (
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            className={btnPrimary}
            disabled={busy || !ready || problems.length > 0 || !report.month_ended}
            onClick={() => run(() => rpc('approve_monthly_report', { p_report: report.report.id, p_expected: report.report.version }), { success: 'اعتُمد التقرير' })}
          >
            {busy ? '…' : submitted ? 'اعتماد التقرير' : 'اعتماد دون إرسال المعلم'}
          </button>
          {/* D173 م-3: لا يُعتمد تقرير فيه خطأ في نطاق الحفظ (بعد الاعتماد لا يُصحَّح إلا بإلغائه، D295) */}
          <span className="text-xs text-ink-muted">
            {!report.month_ended ? 'يُعتمد التقرير بعد نهاية الشهر، حتى يدخل فيه كل ما يُسجَّل.' : problems.length ? `صحّح الأخطاء أعلاه أولاً (${problems.length} طالباً): لا يُعتمد تقرير فيه خطأ.` : 'عند الاعتماد تُحدَّث الأرقام من السجلات وتثبت، ولا يُعدَّل التقرير إلا بإلغاء اعتماده.'}
          </span>
        </div>
      ) : null}
      {report.can_manage && submitted ? (
        <div className="flex flex-wrap items-end gap-3 border-t border-line pt-3">
          <div className="w-full max-w-md">
            <Field label="سبب الإعادة إلى المعلم" htmlFor="mr-return">
              <input id="mr-return" maxLength={500} className={inputCls} value={why} onChange={(e) => setWhy(e.target.value)} />
            </Field>
          </div>
          <button
            type="button"
            className={btnGhost}
            disabled={busy || !ready || why.trim().length < 3}
            onClick={() => run(() => rpc('return_monthly_report', { p_report: report.report.id, p_reason: why, p_expected: report.report.version }), { success: 'أُعيد التقرير إلى المعلم', onOk: () => setWhy('') })}
          >
            إعادة إلى المعلم
          </button>
        </div>
      ) : null}
      {report.can_manage && report.report.status === 'approved' ? (
        <div className="flex flex-wrap items-end gap-3 border-t border-line pt-3">
          <div className="w-full max-w-md">
            <Field label="سبب إلغاء الاعتماد" htmlFor="mr-reason">
              <input id="mr-reason" maxLength={500} className={inputCls} value={reason} onChange={(e) => setReason(e.target.value)} />
            </Field>
          </div>
          <button
            type="button"
            className={btnGhost}
            disabled={busy || !ready || reason.trim().length < 3}
            onClick={() => run(() => rpc('unapprove_monthly_report', { p_report: report.report.id, p_reason: reason, p_expected: report.report.version }), { success: 'أُلغي الاعتماد وعاد التقرير مسودة', onOk: () => setReason('') })}
          >
            إلغاء الاعتماد
          </button>
          <p className="w-full text-xs text-ink-muted">يعود التقرير مسودة بملاحظاته، وتُحدَّث أرقامه من السجلات، ثم يُعتمد من جديد بعد نهاية الشهر.</p>
        </div>
      ) : null}
      {done ? <Notice kind="success">{done}</Notice> : null}
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
