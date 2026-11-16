'use client';

import { useState } from 'react';
import { btnGhost, btnPrimary, Notice, Table, td } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { formatQuarters } from '@/lib/quarters';
import { rowIssues } from '@/lib/reports/circle-export';
import { useAction } from '@/lib/use-action';

export interface ReportData {
  report: { id: string; period: string; status: string; version: number; memorization_time: string | null; approved_at: string | null };
  circle: { id: string; name: string; type: string };
  center: { id: string; name: string } | null;
  teacher: string | null;
  rows: { student_id: string; name: string; new_quarters: number; review_quarters: number; attendance_days: number; completed_quran: boolean; teacher_notes: string | null }[];
  can_manage: boolean;
  can_edit: boolean;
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

export function ReportEditor({ report, starts = {} }: { report: ReportData; starts?: Record<string, string> }) {
  const { busy, error, ready, run } = useAction();
  const totals = report.rows.reduce(
    (t, r) => ({ n: t.n + r.new_quarters, v: t.v + r.review_quarters, c: t.c + (r.completed_quran ? 1 : 0) }),
    { n: 0, v: 0, c: 0 },
  );
  const editable = report.can_edit && report.report.status === 'draft';
  const problems = report.rows.map((r) => ({ name: r.name, issues: rowIssues(r.teacher_notes) })).filter((p) => p.issues.length);
  return (
    <div className="space-y-4">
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
      {report.can_manage && report.report.status === 'draft' ? (
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            className={btnPrimary}
            disabled={busy || !ready}
            onClick={() => run(() => rpc('approve_monthly_report', { p_report: report.report.id, p_expected: report.report.version }), { success: 'اعتُمد التقرير' })}
          >
            {busy ? '…' : 'اعتماد التقرير'}
          </button>
          <span className="text-xs text-ink-muted">بعد الاعتماد لا يُعدَّل التقرير ولا يُعاد حسابه.</span>
        </div>
      ) : null}
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
