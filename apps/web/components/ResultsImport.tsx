'use client';

import { useRef, useState } from 'react';
import { Badge, btnGhost, btnPrimary, Notice, Table, td } from '@/components/ui';
import { useHydrated } from '@/components/useHydrated';
import { describe, rpc } from '@/lib/client-api';
import { buildResultsTemplate, parseResultsWorkbook, type ParsedResultRow, type ResultsTemplate } from '@/lib/import/results-xlsx';
import { useAction } from '@/lib/use-action';

export interface ResultsImportJob {
  id: string;
  row_count: number;
  status: 'applied' | 'voided';
  created_at: string;
}
interface ImportResult {
  applied: boolean;
  errors: { row: number; code: string; reason: string | null }[];
  count: number;
}

/** استيراد نتائج اختبار أو درجات دورة من Excel (4E): تنزيل القالب، تحقق تجريبي، تطبيق ذري، وإلغاء يعيد ما كان قبله */
export function ResultsImport({ template, editable, jobs }: { template: ResultsTemplate; editable: boolean; jobs: ResultsImportJob[] }) {
  const ready = useHydrated();
  const exam = template.kind === 'exam_results';
  const [clearBlanks, setClearBlanks] = useState(false);
  const [fileError, setFileError] = useState<string | null>(null);
  const [issues, setIssues] = useState<{ row: number; message: string }[]>([]);
  const [parsed, setParsed] = useState<{ rows: ParsedResultRow[]; sha: string } | null>(null);
  const [result, setResult] = useState<ImportResult | null>(null);
  const check = useAction();
  const apply = useAction();
  const fileRef = useRef<HTMLInputElement>(null);

  const reset = () => {
    setFileError(null);
    setIssues([]);
    setParsed(null);
    setResult(null);
    if (fileRef.current) fileRef.current.value = '';
  };

  const call = (rows: ParsedResultRow[], sha: string, dry: boolean) =>
    exam
      ? rpc<ImportResult>('import_exam_results', {
          p_exam: template.targetId,
          p_file_sha256: sha,
          p_rows: rows.map((r) => ({ row: r.row, student_id: r.student_id, scores: r.values, mistakes: r.mistakes, hesitations: r.hesitations })),
          p_dry_run: dry,
        })
      : rpc<ImportResult>('import_course_grades', {
          p_course: template.targetId,
          p_file_sha256: sha,
          p_rows: rows.map((r) => ({ row: r.row, student_id: r.student_id, grades: r.values })),
          p_dry_run: dry,
          p_clear_blanks: clearBlanks,
        });

  async function onFile(file: File | undefined) {
    setFileError(null);
    setIssues([]);
    setParsed(null);
    setResult(null);
    if (!file) return;
    const p = await parseResultsWorkbook(file, template);
    if ('error' in p) return setFileError(p.error);
    setIssues(p.issues);
    setParsed({ rows: p.rows, sha: p.sha256 });
    if (p.issues.length || !p.rows.length) return;
    await check.run(() => call(p.rows, p.sha256, true), { onOk: setResult, refresh: false });
  }

  async function download() {
    const wb = await buildResultsTemplate(template);
    const buf = await wb.xlsx.writeBuffer();
    const url = URL.createObjectURL(new Blob([buf as BlobPart], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' }));
    const a = document.createElement('a');
    a.href = url;
    a.download = `قالب-${exam ? 'نتائج' : 'درجات'}-${template.title}.xlsx`;
    a.click();
    URL.revokeObjectURL(url);
  }

  const canApply = parsed && result && !result.applied && result.errors.length === 0 && issues.length === 0;

  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-3">
        <button type="button" className={btnGhost} disabled={!ready} onClick={download}>
          تنزيل القالب (Excel)
        </button>
        {editable ? (
          <>
            <input
              ref={fileRef}
              type="file"
              accept=".xlsx"
              aria-label="ملف الدرجات"
              disabled={!ready || check.busy || apply.busy}
              onChange={(e) => onFile(e.target.files?.[0])}
              className="block text-sm file:me-3 file:rounded-lg file:border-0 file:bg-navy file:px-3 file:py-2 file:text-white disabled:opacity-50"
            />
            {!exam ? (
              <label className="flex items-center gap-2 text-sm text-ink-muted">
                <input type="checkbox" checked={clearBlanks} onChange={(e) => { setClearBlanks(e.target.checked); reset(); }} />
                مسح الدرجات للخلايا الفارغة
              </label>
            ) : null}
          </>
        ) : (
          <span className="text-sm text-ink-muted">الاستيراد متاح فقط والرصد مفتوح.</span>
        )}
      </div>
      <p className="text-xs text-ink-muted">يُرفض الملف كله إن وُجد فيه صف خاطئ. المجموع والتقدير يحسبهما الخادم. الاعتماد يبقى خطوة منفصلة بعد الاستيراد.</p>

      {fileError ? <Notice kind="error">{fileError}</Notice> : null}
      {check.error ? <Notice kind="error">{check.error}</Notice> : null}

      {issues.length || (result && result.errors.length) ? (
        <Table head={['الصف', 'المشكلة']}>
          {issues.map((i) => (
            <tr key={`c${i.row}`}>
              <td className={`${td} tabular-nums`}>{i.row}</td>
              <td className={td}>{i.message}</td>
            </tr>
          ))}
          {(result?.errors ?? []).map((e, k) => (
            <tr key={`s${k}`}>
              <td className={`${td} tabular-nums`}>{e.row}</td>
              <td className={td}>{describe(e.code, e.reason ? { reason: e.reason } : undefined)}</td>
            </tr>
          ))}
        </Table>
      ) : null}

      {canApply ? (
        <div className="flex flex-wrap items-center gap-3">
          <Badge tone="green">{result!.count} صف صالح</Badge>
          <button
            type="button"
            className={btnPrimary}
            disabled={apply.busy}
            onClick={() =>
              apply.run(() => call(parsed!.rows, parsed!.sha, false), {
                onOk: (r) => {
                  setResult(r);
                  setParsed(null);
                },
              })
            }
          >
            {apply.busy ? 'جارٍ التطبيق…' : `تطبيق ${result!.count} صف`}
          </button>
          {apply.error ? <Notice kind="error">{apply.error}</Notice> : null}
        </div>
      ) : null}
      {result?.applied ? <Notice kind="success">تم الاستيراد: {result.count} صف.</Notice> : null}

      {jobs.length ? (
        <Table head={['التاريخ', 'الصفوف', 'الحالة', '']}>
          {jobs.map((j) => (
            <tr key={j.id}>
              <td className={`${td} tabular-nums`}>{j.created_at.slice(0, 10)}</td>
              <td className={`${td} tabular-nums`}>{j.row_count}</td>
              <td className={td}>
                <Badge tone={j.status === 'applied' ? 'green' : 'gray'}>{j.status === 'applied' ? 'مطبَّق' : 'ملغى'}</Badge>
              </td>
              <td className={td}>{j.status === 'applied' && editable ? <VoidImport jobId={j.id} /> : null}</td>
            </tr>
          ))}
        </Table>
      ) : null}
    </div>
  );
}

function VoidImport({ jobId }: { jobId: string }) {
  const [open, setOpen] = useState(false);
  const { busy, error, ready, run } = useAction();
  if (!open)
    return (
      <button type="button" className={btnGhost} disabled={!ready} onClick={() => setOpen(true)}>
        إلغاء الاستيراد
      </button>
    );
  return (
    <form
      method="post"
      className="flex flex-wrap items-center gap-2"
      onSubmit={async (e) => {
        e.preventDefault();
        const reason = String(new FormData(e.currentTarget).get('reason') ?? '');
        const ok = await run(() => rpc('void_import', { p_job: jobId, p_reason: reason }), { success: 'أُلغي الاستيراد وعادت الدرجات كما كانت قبله' });
        if (ok !== null) setOpen(false);
      }}
    >
      <input name="reason" required minLength={3} maxLength={500} placeholder="سبب الإلغاء" aria-label="سبب الإلغاء" className="w-48 rounded-lg border border-line px-3 py-1.5 text-sm" />
      <button type="submit" className={btnGhost} disabled={busy}>
        تأكيد
      </button>
      <button type="button" className={btnGhost} onClick={() => setOpen(false)}>
        تراجع
      </button>
      {error ? <span className="text-xs text-bad-fg">{error}</span> : null}
    </form>
  );
}
