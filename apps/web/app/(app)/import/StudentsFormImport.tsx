'use client';

import { useRef, useState } from 'react';
import { Badge, btnGhost, btnPrimary, Card, Meter, Notice, Table, td } from '@/components/ui';
import { useHydrated } from '@/components/useHydrated';
import { adminApi } from '@/lib/client-api';
import { createSupabaseBrowser } from '@/lib/supabase/client';
import { cleanText, parseStudentsForm, usernameFor, type CenterRef, type FormRow, type ParsedForm } from '@/lib/import/students-form';

interface Change {
  field: string;
  before: unknown;
  after: unknown;
}
interface RowResult {
  row: number;
  status: 'new' | 'updated' | 'unchanged' | 'error';
  student_id?: string;
  changes?: Change[];
  warnings?: string[];
  messages?: string[];
  placement?: { circle: string; action: string } | null;
}
interface RunResult {
  rows: RowResult[];
  batch_id: string | null;
  summary: { new: number; updated: number; unchanged: number; error: number };
}
export interface Batch {
  id: string;
  file_name: string | null;
  total_rows: number;
  summary: { new: number; updated: number; unchanged: number; error: number };
  created_at: string;
  by: string;
}

const FIELD_AR: Record<string, string> = {
  birth_date: 'تاريخ الميلاد',
  gender: 'الجنس',
  national_id: 'رقم الهوية',
  whatsapp: 'الواتساب',
  delivery_mode: 'نظام التسميع',
  memorized_juz: 'الأجزاء المحفوظة',
  ahkam_courses: 'الدورات',
  other_courses: 'دورات أخرى',
  form_program: 'البرنامج (النموذج)',
  joined_at: 'تاريخ الالتحاق',
  plan_quarters: 'خطة الشهر (أرباع)',
  enrollment: 'التسجيل في الحلقة',
};
const STATUS: Record<RowResult['status'], { label: string; tone: 'green' | 'gold' | 'gray' | 'red' }> = {
  new: { label: 'جديد', tone: 'green' },
  updated: { label: 'تحديث', tone: 'gold' },
  unchanged: { label: 'دون تغيير', tone: 'gray' },
  error: { label: 'مرفوض', tone: 'red' },
};
const show = (v: unknown) => (v == null || v === '' ? '—' : Array.isArray(v) ? v.join('، ') : String(v));

async function sha256(buf: ArrayBuffer): Promise<string> {
  const d = await crypto.subtle.digest('SHA-256', buf);
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

async function call(rows: FormRow[], apply: boolean, sha: string, name: string, total: number): Promise<{ ok: true; data: RunResult } | { ok: false; message: string }> {
  const { data } = await createSupabaseBrowser().auth.getSession();
  const token = data.session?.access_token;
  if (!token) return { ok: false, message: 'انتهت الجلسة: أعد الدخول' };
  const res = await fetch('/api/v1/import/students-form', {
    method: 'POST',
    headers: { 'content-type': 'application/json', authorization: `Bearer ${token}` },
    body: JSON.stringify({ apply, file_sha256: sha, file_name: name, total, rows: rows.map(({ center_name: _c, submitted_at: _s, ...r }) => r) }),
  });
  const json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
  if (!res.ok) return { ok: false, message: typeof json.message === 'string' ? json.message : `تعذّر التنفيذ (${res.status})` };
  return { ok: true, data: json as unknown as RunResult };
}

export function StudentsFormImport({ centers, history }: { centers: CenterRef[]; history: Batch[] }) {
  const ready = useHydrated();
  const fileRef = useRef<HTMLInputElement>(null);
  const [error, setError] = useState<string | null>(null);
  const [parsed, setParsed] = useState<ParsedForm | null>(null);
  const [meta, setMeta] = useState<{ sha: string; name: string } | null>(null);
  const [plan, setPlan] = useState<RunResult | null>(null);
  const [busy, setBusy] = useState<string | null>(null);
  const [progress, setProgress] = useState<{ done: number; total: number } | null>(null);
  const [final, setFinal] = useState<{ result: RunResult; created: Map<number, string>; failed: Map<number, string> } | null>(null);
  const [filter, setFilter] = useState<'all' | RowResult['status']>('all');

  function reset() {
    setError(null);
    setParsed(null);
    setMeta(null);
    setPlan(null);
    setFinal(null);
    setProgress(null);
    setFilter('all');
    if (fileRef.current) fileRef.current.value = '';
  }

  async function onFile(file: File | undefined) {
    reset();
    if (!file) return;
    if (file.size > 10 * 1024 * 1024) return setError('الملف أكبر من 10 ميغابايت');
    setBusy('قراءة الملف…');
    try {
      const buf = await file.arrayBuffer();
      const ExcelJS = (await import('exceljs')).default;
      const wb = new ExcelJS.Workbook();
      try {
        await wb.xlsx.load(buf);
      } catch {
        return setError('تعذّرت قراءة الملف: تأكد أنه ملف Excel (.xlsx) سليم');
      }
      const ws = wb.worksheets[0];
      if (!ws) return setError('الملف لا يحوي أوراقاً');
      const grid: unknown[][] = [];
      ws.eachRow({ includeEmpty: true }, (row, n) => {
        const cells: unknown[] = [];
        for (let c = 1; c <= ws.columnCount; c++) {
          const v = row.getCell(c).value;
          cells.push(v && typeof v === 'object' && !(v instanceof Date) ? ('result' in v ? (v as { result: unknown }).result : 'richText' in v ? (v as { richText: { text: string }[] }).richText.map((t) => t.text).join('') : 'text' in v ? (v as { text: string }).text : '') : v);
        }
        grid[n - 1] = cells;
      });
      for (let i = 0; i < grid.length; i++) grid[i] ??= [];
      const out = parseStudentsForm(grid, centers);
      if (!out.ok) return setError(out.error);
      const sha = await sha256(buf);
      setParsed(out.data);
      setMeta({ sha, name: file.name });
      if (!out.data.rows.length) return;
      setBusy('فحص الصفوف مع النظام…');
      const res = await call(out.data.rows, false, sha, file.name, out.data.totalRows);
      if (!res.ok) return setError(res.message);
      setPlan(res.data);
    } finally {
      setBusy(null);
    }
  }

  async function apply() {
    if (!parsed || !meta || !plan) return;
    const byRow = new Map(parsed.rows.map((r) => [r.row, r]));
    const created = new Map<number, string>();
    const failed = new Map<number, string>();
    // ١) الحسابات الجديدة (D170: اسم الدخول رقم الهوية). الفشل يُسجَّل للصف ولا يوقف البقية، وإعادة الرفع آمنة.
    const toCreate = plan.rows.filter((p) => p.status === 'new');
    setProgress({ done: 0, total: toCreate.length });
    setBusy('إنشاء الحسابات الجديدة…');
    for (const [i, p] of toCreate.entries()) {
      const row = byRow.get(p.row)!;
      const username = usernameFor(row);
      if (!username) {
        failed.set(p.row, 'رقم الهوية (9 أو 14 رقماً) مطلوب لإنشاء حساب الدخول');
      } else {
        const res = await adminApi<{ temporary_password: string }>('/users', {
          kind: 'student',
          full_name: row.full_name,
          username,
          center_id: row.center_id,
          ...(row.gender ? { gender: row.gender } : {}),
          ...(row.birth_date ? { birth_date: row.birth_date } : {}),
        });
        if (res.ok) created.set(p.row, res.data.temporary_password);
        else {
          failed.set(p.row, res.message);
          if (res.code === 'forbidden' || res.code === 'unauthenticated') {
            for (const rest of toCreate.slice(i + 1)) failed.set(rest.row, 'لم يُنفَّذ (توقف الاستيراد: الصلاحية أو الجلسة)');
            setProgress({ done: toCreate.length, total: toCreate.length });
            break;
          }
        }
      }
      setProgress({ done: i + 1, total: toCreate.length });
    }
    // ٢) التطبيق الذري لكل الصفوف (الجديدة صارت قائمة): معاملة واحدة، فأي خطأ غير متوقع يتراجع كله
    setBusy('تطبيق البيانات (معاملة واحدة)…');
    const res = await call(parsed.rows, true, meta.sha, meta.name, parsed.totalRows);
    setBusy(null);
    setProgress(null);
    if (!res.ok) return setError(`تراجع التطبيق كاملاً ولم يُحفظ شيء من البيانات: ${res.message}. الحسابات المنشأة (${created.size}) باقية، وإعادة رفع الملف تُكمل بأمان.`);
    setFinal({ result: res.data, created, failed });
  }

  async function download() {
    if (!final) return;
    const ExcelJS = (await import('exceljs')).default;
    const { BRAND, argb } = await import('@/lib/brand');
    const wb = new ExcelJS.Workbook();
    const ws = wb.addWorksheet('نتائج الاستيراد', { views: [{ rightToLeft: true }] });
    const head = ws.addRow(['الصف', 'الاسم', 'الحالة', 'ما تغيّر', 'تنبيهات', 'كلمة المرور المؤقتة']);
    head.eachCell((c) => {
      c.font = { bold: true, size: 14, color: { argb: argb(BRAND.navy) } };
      c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.gold) } };
      c.alignment = { horizontal: 'center', vertical: 'middle', readingOrder: 'rtl' };
    });
    const names = new Map(parsed?.rows.map((r) => [r.row, r.full_name]) ?? []);
    for (const r of final.result.rows) {
      const failedMsg = final.failed.get(r.row);
      ws.addRow([
        r.row,
        names.get(r.row) ?? '',
        failedMsg ? 'مرفوض' : STATUS[r.status].label,
        (r.changes ?? []).map((c) => `${FIELD_AR[c.field] ?? c.field}: ${show(c.before)} ← ${show(c.after)}`).join(' | '),
        [...(failedMsg ? [failedMsg] : []), ...(r.messages ?? []), ...(r.warnings ?? [])].join(' | '),
        final.created.get(r.row) ?? '',
      ]);
    }
    for (const e of parsed?.errors ?? []) ws.addRow([e.row, '', 'مرفوض', '', `${e.column}: ${e.message}`, '']);
    ws.columns.forEach((c) => (c.width = 28));
    const blob = new Blob([await wb.xlsx.writeBuffer()], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = 'students-import-results.xlsx';
    a.click();
    URL.revokeObjectURL(a.href);
  }

  const names = new Map(parsed?.rows.map((r) => [r.row, r.full_name]) ?? []);
  const shown = (final ? final.result.rows : (plan?.rows ?? [])).filter((r) => filter === 'all' || r.status === filter);
  const sum = final?.result.summary ?? plan?.summary;
  const applicable = plan ? plan.summary.new + plan.summary.updated > 0 : false;

  return (
    <div className="space-y-5">
      <Card title="1) ارفع ملف «بيانات الطلاب» (Excel)">
        <p className="mb-3 text-sm text-ink-muted">
          يُتعرَّف على الأعمدة بعناوينها (المركز، اسم الطالب، تاريخ الميلاد، الهوية، الواتساب، البرنامج، نظام التسميع، الأجزاء، الخطة، الدورات، الالتحاق، المحفظ). يُطابَق الطالب بالاسم + الميلاد + المركز، فيُضاف الجديد ويُحدَّث المتغيّر ويُترك غير المتغيّر، ولا يُحذف أحد ولا يمسح الفارغ شيئاً.
        </p>
        <input
          ref={fileRef}
          type="file"
          accept=".xlsx"
          disabled={!ready || !!busy}
          onChange={(e) => onFile(e.target.files?.[0])}
          className="block text-sm file:me-3 file:rounded-lg file:border-0 file:bg-navy file:px-3 file:py-2 file:text-white disabled:opacity-50"
        />
        {busy ? <p className="mt-3 text-sm text-ink-muted">{busy}</p> : null}
        {error ? (
          <div className="mt-3">
            <Notice kind="error">{error}</Notice>
          </div>
        ) : null}
      </Card>

      {parsed && sum ? (
        <Card title={final ? '3) تقرير الاستيراد' : '2) معاينة قبل التأكيد'}>
          <p className="mb-3 flex flex-wrap gap-2 text-sm">
            <Badge tone="gray">{parsed.totalRows} صف في الملف</Badge>
            <Badge tone="green">{sum.new} جديد</Badge>
            <Badge tone="gold">{sum.updated} تحديث</Badge>
            <Badge tone="gray">{sum.unchanged} دون تغيير</Badge>
            <Badge tone={sum.error + parsed.errors.length ? 'red' : 'gray'}>{sum.error + parsed.errors.length} مرفوض</Badge>
            {parsed.merged.length ? <Badge tone="info">{parsed.merged.length} تكرار دُمج داخل الملف</Badge> : null}
          </p>
          {final ? (
            <Notice kind="success">
              اكتمل التطبيق في معاملة واحدة{final.created.size ? ` وأُنشئ ${final.created.size} حساب` : ''}. {final.failed.size ? `تعذّر إنشاء ${final.failed.size} حساب (انظر الجدول).` : ''}
            </Notice>
          ) : null}
          {progress ? <Meter value={progress.done} max={Math.max(progress.total, 1)} label={`إنشاء الحسابات ${progress.done} / ${progress.total}`} /> : null}

          {parsed.errors.length ? (
            <div className="mb-4">
              <h4 className="mb-2 text-sm font-bold text-navy">صفوف مرفوضة من الملف ({parsed.errors.length}): لن تُستورد</h4>
              <Table head={['الصف', 'العمود', 'المشكلة']}>
                {parsed.errors.map((e, i) => (
                  <tr key={i}>
                    <td className={`${td} tabular-nums`}>{e.row}</td>
                    <td className={td}>{e.column}</td>
                    <td className={td}>{e.message}</td>
                  </tr>
                ))}
              </Table>
            </div>
          ) : null}

          <div className="mb-3 flex flex-wrap gap-2">
            {(['all', 'new', 'updated', 'unchanged', 'error'] as const).map((k) => (
              <button key={k} type="button" onClick={() => setFilter(k)} className={`rounded-full border px-3 py-1 text-xs font-bold ${filter === k ? 'border-navy bg-navy text-white' : 'border-line bg-white text-ink'}`}>
                {k === 'all' ? 'الكل' : STATUS[k].label}
              </button>
            ))}
          </div>
          <Table head={['الصف', 'الاسم', 'الحالة', 'ما سيتغيّر / تغيّر', 'تنبيهات']}>
            {shown.map((r) => {
              const failedMsg = final?.failed.get(r.row);
              return (
                <tr key={r.row}>
                  <td className={`${td} tabular-nums`}>{r.row}</td>
                  <td className={td}>{names.get(r.row) ?? ''}</td>
                  <td className={td}>
                    <Badge tone={failedMsg ? 'red' : STATUS[r.status].tone}>{failedMsg ? 'مرفوض' : STATUS[r.status].label}</Badge>
                  </td>
                  <td className={`${td} text-xs leading-6`}>
                    {(r.changes ?? []).map((c) => (
                      <div key={c.field}>
                        <b className="text-gold-700">{FIELD_AR[c.field] ?? c.field}:</b> {show(c.before)} ← {show(c.after)}
                      </div>
                    ))}
                    {r.placement ? <div className="text-ink-muted">الحلقة: {r.placement.circle}</div> : null}
                    {r.status === 'new' && !failedMsg ? <span className="text-ink-muted">يُنشأ حساب جديد (اسم الدخول رقم الهوية)</span> : null}
                  </td>
                  <td className={`${td} text-xs leading-6`}>
                    {[...(failedMsg ? [failedMsg] : []), ...(r.messages?.filter(() => r.status === 'error') ?? []), ...(r.warnings ?? [])].map((m, i) => (
                      <div key={i}>{m}</div>
                    ))}
                  </td>
                </tr>
              );
            })}
          </Table>

          <div className="mt-4 flex flex-wrap items-center gap-3">
            {!final ? (
              <button type="button" className={btnPrimary} disabled={!!busy || !applicable} onClick={apply}>
                {busy ? 'جارٍ التنفيذ…' : `تأكيد الاستيراد (${sum.new} جديد، ${sum.updated} تحديث)`}
              </button>
            ) : (
              <button type="button" className={btnPrimary} onClick={download}>
                تنزيل التقرير (Excel){final.created.size ? ' مع كلمات المرور' : ''}
              </button>
            )}
            <button type="button" className={btnGhost} onClick={reset} disabled={!!busy}>
              {final ? 'استيراد ملف آخر' : 'إلغاء'}
            </button>
          </div>
          {!applicable && !final ? <p className="mt-3 text-sm text-ink-muted">لا إضافة ولا تحديث في هذا الملف: كل ما فيه مطابق لما في النظام.</p> : null}
          {final?.created.size ? <p className="mt-3 text-sm text-ink-muted">كلمات المرور المؤقتة لا تُعرض مرة أخرى؛ نزّل التقرير واحفظه في مكان آمن.</p> : null}
          {parsed.warnings.length && !final ? <p className="mt-3 text-sm text-ink-muted">التنبيهات أعلاه لا تمنع الصف: يُستورد بما صحّ فيه، ويُهمل الحقل المعيب (مذكور بجانبه).</p> : null}
        </Card>
      ) : null}

      <Card title="سجل الاستيرادات السابقة">
        {history.length ? (
          <Table head={['التاريخ', 'الملف', 'المنفِّذ', 'الصفوف', 'جديد', 'تحديث', 'دون تغيير', 'مرفوض']}>
            {history.map((h) => (
              <tr key={h.id}>
                <td className={`${td} tabular-nums`}>{new Date(h.created_at).toLocaleString('ar-EG-u-nu-latn')}</td>
                <td className={td}>{cleanText(h.file_name)}</td>
                <td className={td}>{h.by}</td>
                <td className={`${td} tabular-nums`}>{h.total_rows}</td>
                <td className={`${td} tabular-nums`}>{h.summary.new}</td>
                <td className={`${td} tabular-nums`}>{h.summary.updated}</td>
                <td className={`${td} tabular-nums`}>{h.summary.unchanged}</td>
                <td className={`${td} tabular-nums`}>{h.summary.error}</td>
              </tr>
            ))}
          </Table>
        ) : (
          <p className="text-sm text-ink-muted">لا استيرادات سابقة.</p>
        )}
      </Card>
    </div>
  );
}
