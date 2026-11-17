'use client';

import { useRef, useState } from 'react';
import { Badge, btnGhost, btnPrimary, Card, Field, inputCls, Notice, Table, td } from '@/components/ui';
import { useHydrated } from '@/components/useHydrated';
import { describe, rpc } from '@/lib/client-api';
import { convertWorkRows, type RowIssue, type WorkImportKind } from '@/lib/import/work-rows';
import { buildWorkTemplate, parseWorkWorkbook } from '@/lib/import/work-xlsx';
import { useAction } from '@/lib/use-action';

interface Center {
  id: string;
  name: string;
}
export interface ImportJob {
  id: string;
  kind: WorkImportKind;
  center_name: string;
  row_count: number;
  status: 'applied' | 'voided';
  created_at: string;
}
interface ServerError {
  row: number;
  code: string;
  reason: string | null;
}
interface ImportResult {
  applied: boolean;
  dry_run?: boolean;
  job_id?: string;
  errors: ServerError[];
  count: number;
  /** تواريخ الحلقات: بماذا طوبق كل صف (للمراجعة قبل التطبيق) */
  matches?: { row: number; circle: string; type: string; teacher: string | null }[];
}

const rowMessage = (e: ServerError) => describe(e.code, e.reason ? { reason: e.reason } : undefined);

const KIND_AR: Record<WorkImportKind, string> = { student_work: 'أعمال الطلاب', teacher_attendance: 'حضور المعلمين', monthly_summary: 'ملخص التقرير الشهري', circle_dates: 'تواريخ الحلقات والدورات' };

export function WorkImportClient({ workCenters, attendanceCenters, summaryCenters, jobs }: { workCenters: Center[]; attendanceCenters: Center[]; summaryCenters: Center[]; jobs: ImportJob[] }) {
  const ready = useHydrated();
  const [kind, setKind] = useState<WorkImportKind>(workCenters.length ? 'student_work' : attendanceCenters.length ? 'teacher_attendance' : 'monthly_summary');
  const centers = kind === 'student_work' ? workCenters : kind === 'teacher_attendance' ? attendanceCenters : summaryCenters;
  const noSha = kind === 'monthly_summary' || kind === 'circle_dates';
  const [centerId, setCenterId] = useState('');
  const [fileError, setFileError] = useState<string | null>(null);
  const [parsed, setParsed] = useState<{ rows: Record<string, unknown>[]; sha: string } | null>(null);
  const [clientIssues, setClientIssues] = useState<RowIssue[]>([]);
  const [result, setResult] = useState<ImportResult | null>(null);
  const check = useAction();
  const apply = useAction();
  const fileRef = useRef<HTMLInputElement>(null);

  function reset() {
    setFileError(null);
    setParsed(null);
    setClientIssues([]);
    setResult(null);
    if (fileRef.current) fileRef.current.value = '';
  }
  const fn = kind === 'student_work' ? 'import_student_work' : kind === 'teacher_attendance' ? 'import_teacher_attendance' : kind === 'circle_dates' ? 'import_circle_dates' : 'import_monthly_summary';
  // ملخص التقرير الشهري آمن الإعادة فلا يحتاج بصمة الملف
  const args = (rows: Record<string, unknown>[], sha: string, dry: boolean) =>
    noSha ? { p_center: centerId, p_rows: rows, p_dry_run: dry } : { p_center: centerId, p_file_sha256: sha, p_rows: rows, p_dry_run: dry };

  async function onFile(file: File | undefined) {
    reset();
    if (!file || !centerId) return;
    const p = await parseWorkWorkbook(file, kind);
    if ('error' in p) return setFileError(p.error);
    const { rows, issues } = convertWorkRows(kind, p.rows);
    setClientIssues(issues);
    setParsed({ rows, sha: p.sha256 });
    if (issues.length || !rows.length) return;
    await check.run(() => rpc<ImportResult>(fn, args(rows, p.sha256, true)), {
      onOk: setResult,
      refresh: false,
    });
  }

  async function onApply() {
    if (!parsed) return;
    await apply.run(() => rpc<ImportResult>(fn, args(parsed.rows, parsed.sha, false)), {
      onOk: (r) => {
        setResult(r);
        setParsed(null);
      },
    });
  }

  async function downloadTemplate() {
    const wb = await buildWorkTemplate(kind);
    const buf = await wb.xlsx.writeBuffer();
    const url = URL.createObjectURL(new Blob([buf as BlobPart], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' }));
    const a = document.createElement('a');
    a.href = url;
    a.download = kind === 'student_work' ? 'قالب-أعمال-الطلاب.xlsx' : kind === 'teacher_attendance' ? 'قالب-حضور-المعلمين.xlsx' : kind === 'circle_dates' ? 'قالب-تواريخ-الحلقات-والدورات.xlsx' : 'قالب-ملخص-التقرير-الشهري.xlsx';
    a.click();
    URL.revokeObjectURL(url);
  }

  // تواريخ الحلقات (D112): يُحفظ الصحيح ويُعرض الخاطئ، والإعادة بعد التصحيح آمنة
  const partial = kind === 'circle_dates';
  const validCount = result ? result.count - (partial ? result.errors.length : 0) : 0;
  const canApply =
    parsed && result && !result.applied && clientIssues.length === 0 && (result.errors.length === 0 || (partial && validCount > 0));

  return (
    <div className="space-y-5">
      <Card title="استيراد سجلات سابقة (أعمال الطلاب وحضور المعلمين)">
        <p className="mb-3 text-sm text-ink-muted">
          يُرفض الملف كله إن وُجد فيه صف خاطئ، ويمرّ كل صف بقواعد الإدخال اليدوي نفسها. الملف نفسه لا يُطبَّق مرتين، ويمكن إلغاء استيراد كامل لاحقاً.
        </p>
        <div className="flex flex-wrap items-end gap-3">
          <Field label="ما الذي تستورده؟" htmlFor="wi-kind">
            <select
              id="wi-kind"
              value={kind}
              onChange={(e) => {
                setKind(e.target.value as WorkImportKind);
                setCenterId('');
                reset();
              }}
              className={inputCls}
            >
              {workCenters.length ? <option value="student_work">أعمال الطلاب</option> : null}
              {attendanceCenters.length ? <option value="teacher_attendance">حضور المعلمين</option> : null}
              {summaryCenters.length ? <option value="monthly_summary">ملخص التقرير الشهري (الدروس واللقاءات)</option> : null}
              {summaryCenters.length ? <option value="circle_dates">تواريخ الحلقات والدورات (البداية والنهاية)</option> : null}
            </select>
          </Field>
          <Field label="المركز" htmlFor="wi-center">
            <select
              id="wi-center"
              value={centerId}
              onChange={(e) => {
                setCenterId(e.target.value);
                reset();
              }}
              className={`${inputCls} min-w-48`}
            >
              <option value="" disabled>
                اختر المركز
              </option>
              {centers.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </Field>
          <button type="button" className={btnGhost} disabled={!ready} onClick={downloadTemplate}>
            تنزيل القالب (Excel)
          </button>
        </div>
        <div className="mt-4">
          <input
            ref={fileRef}
            type="file"
            accept=".xlsx"
            disabled={!ready || !centerId || check.busy || apply.busy}
            onChange={(e) => onFile(e.target.files?.[0])}
            className="block text-sm file:me-3 file:rounded-lg file:border-0 file:bg-navy file:px-3 file:py-2 file:text-white disabled:opacity-50"
          />
          {!centerId ? <p className="mt-2 text-sm text-ink-muted">اختر المركز لتفعيل الرفع.</p> : null}
        </div>
        {fileError ? <div className="mt-3"><Notice kind="error">{fileError}</Notice></div> : null}
        {check.error ? <div className="mt-3"><Notice kind="error">{check.error}</Notice></div> : null}
      </Card>

      {clientIssues.length || (result && result.errors.length) ? (
        <Card title="أخطاء في الملف">
          <Table head={['الصف', 'المشكلة']}>
            {clientIssues.map((i) => (
              <tr key={`c${i.rowNumber}`}>
                <td className={`${td} tabular-nums`}>{i.rowNumber}</td>
                <td className={td}>{i.messages.join('، ')}</td>
              </tr>
            ))}
            {(result?.errors ?? []).map((e, idx) => (
              <tr key={`s${idx}`}>
                <td className={`${td} tabular-nums`}>{e.row}</td>
                <td className={td}>{rowMessage(e)}</td>
              </tr>
            ))}
          </Table>
          <p className="mt-3 text-sm text-ink-muted">{result?.applied ? 'هذه الصفوف لم تُحفظ: صحّحها وأعد رفع الملف.' : partial ? 'يمكنك حفظ الصحيح الآن (أسفل)، وتصحيح هذه ثم إعادة الرفع.' : 'لم يُطبَّق شيء. صحّح الملف وأعد رفعه.'}</p>
        </Card>
      ) : null}

      {result?.matches?.length ? (
        <Card title="بماذا طوبقت الصفوف (راجعها قبل التطبيق)">
          <Table head={['الصف', 'الحلقة أو الدورة في النظام', 'معلمها']}>
            {result.matches.map((m) => (
              <tr key={m.row}>
                <td className={`${td} tabular-nums`}>{m.row}</td>
                <td className={`${td} font-bold`}>{m.circle}</td>
                <td className={td}>{m.teacher ?? '—'}</td>
              </tr>
            ))}
          </Table>
        </Card>
      ) : null}

      {canApply ? (
        <Card title="جاهز للتطبيق">
          <p className="mb-3 text-sm">
            <Badge tone="green">{validCount} صف صالح</Badge>{' '}
            {partial && result!.errors.length
              ? `يُحفظ الصحيح الآن، والصفوف الخاطئة (${result!.errors.length}) تبقى في القائمة أعلاه: صحّحها وأعد رفع الملف، فيُحفظ ما تغيّر.`
              : 'اجتاز التحقق الكامل. التطبيق ذرّي: إما كلها أو لا شيء.'}
          </p>
          <button type="button" className={btnPrimary} disabled={apply.busy} onClick={onApply}>
            {apply.busy ? 'جارٍ التطبيق…' : `تطبيق ${validCount} صف`}
          </button>
          {apply.error ? <div className="mt-3"><Notice kind="error">{apply.error}</Notice></div> : null}
        </Card>
      ) : null}

      {result?.applied ? <Notice kind="success">تم الاستيراد: {result.count} صف. سجلات الأعمال والحضور تُلغى كاملةً من القائمة أدناه، وملخص الشهر يُعدَّل من صفحة التقرير.</Notice> : null}

      <Card title="عمليات الاستيراد السابقة">
        {jobs.length ? (
          <Table head={['النوع', 'المركز', 'الصفوف', 'التاريخ', 'الحالة', '']}>
            {jobs.map((j) => (
              <tr key={j.id}>
                <td className={td}>{KIND_AR[j.kind]}</td>
                <td className={td}>{j.center_name}</td>
                <td className={`${td} tabular-nums`}>{j.row_count}</td>
                <td className={`${td} tabular-nums`}>{j.created_at.slice(0, 10)}</td>
                <td className={td}>
                  <Badge tone={j.status === 'applied' ? 'green' : 'gray'}>{j.status === 'applied' ? 'مطبَّق' : 'ملغى'}</Badge>
                </td>
                <td className={td}>{j.status === 'applied' ? <VoidImport jobId={j.id} /> : null}</td>
              </tr>
            ))}
          </Table>
        ) : (
          <p className="text-sm text-ink-muted">لا عمليات استيراد بعد.</p>
        )}
      </Card>
    </div>
  );
}

function VoidImport({ jobId }: { jobId: string }) {
  const [open, setOpen] = useState(false);
  const { busy, error, ready, run } = useAction();
  if (!open) {
    return (
      <button type="button" className={btnGhost} disabled={!ready} onClick={() => setOpen(true)}>
        إلغاء الاستيراد
      </button>
    );
  }
  return (
    <form
      method="post"
      className="flex flex-wrap items-center gap-2"
      onSubmit={async (e) => {
        e.preventDefault();
        const reason = String(new FormData(e.currentTarget).get('reason') ?? '');
        const ok = await run(() => rpc('void_import', { p_job: jobId, p_reason: reason }));
        if (ok !== null) setOpen(false);
      }}
    >
      <input name="reason" required minLength={3} maxLength={500} placeholder="سبب الإلغاء" className={`${inputCls} w-48`} aria-label="سبب الإلغاء" />
      <button type="submit" className="rounded-lg border border-bad-bd bg-white px-3 py-1.5 text-sm text-bad-fg hover:bg-bad-bg" disabled={busy}>
        تأكيد
      </button>
      <button type="button" className={btnGhost} onClick={() => setOpen(false)}>
        تراجع
      </button>
      {error ? <span className="text-xs text-bad-fg">{error}</span> : null}
    </form>
  );
}
