'use client';

// رفع تقرير شهر المعلم كما هو (D225، spec/91 م-1): يُقرأ الملف في المتصفح ويُعرض ما سيُكتب لكل طالب بحالته
// (جاهز، يحتاج تأكيداً، لا يُكتب حتى يُحسم)، ويُطابَق بطلاب الحلقة في الشهر. المعاينة لا تكتب شيئاً؛ الحفظ في م-2.
import { useMemo, useState } from 'react';
import { Badge, inputCls } from '@/components/ui';
import type { CircleExport } from '@/lib/reports/circle-export';
import {
  buildPreview, formatQuranEnd, parseTeacherSheetFile, type Level, type Preview, type PreviewRow, type ProgramCode, type RosterStudent,
} from '@/lib/import/teacher-month-sheet';

const th = 'border border-navy bg-gold px-2 py-1.5 text-center text-xs font-extrabold text-navy';
const td = 'border border-navy px-2 py-1 text-center text-xs text-navy';
const PROGRAM_AR: Record<ProgramCode, string> = { hifz: 'تحفيظ', arabic_reading: 'قراءة عربية', tathbeet: 'تثبيت', tajweed_improvement: 'تحسين تلاوة' };
const LEVEL: Record<Level, { tone: 'green' | 'gold' | 'red'; label: string }> = {
  ok: { tone: 'green', label: 'جاهز' },
  warn: { tone: 'gold', label: 'يحتاج تأكيداً' },
  error: { tone: 'red', label: 'لا يُكتب حتى يُحسم' },
};
const DASH = '—';
const num = (v: number | null) => (v === null ? DASH : v);

function rangeCells(r: PreviewRow): [string, string] {
  if (!r.range) return [DASH, DASH];
  if (r.range.kind === 'pages') return [`صفحة ${r.range.from}`, `صفحة ${r.range.to}`];
  return [formatQuranEnd(r.range.from), formatQuranEnd(r.range.to) + (r.range.descending ? ' ↓' : '')];
}

/** طلاب الحلقة في الشهر من كشفه، ومن له رصد يومي فيه (حفظ أو مراجعة أو قراءة أو حضور أو غياب) */
export function rosterOf(d: CircleExport): RosterStudent[] {
  return d.rows.map((r) => ({
    id: r.student_id,
    name: r.name,
    has_month_records: r.new_quarters > 0 || r.review_quarters > 0 || (r.program_pages ?? 0) > 0 || r.attendance_days > 0 || r.absence_days > 0,
  }));
}

export function TeacherSheetUpload({ d, month }: { d: CircleExport; month: string }) {
  const [preview, setPreview] = useState<Preview | null>(null);
  const [fileName, setFileName] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [filter, setFilter] = useState<'all' | Level>('all');
  const roster = useMemo(() => rosterOf(d), [d]);
  const shown = preview ? preview.rows.filter((r) => filter === 'all' || r.level === filter) : [];

  async function onFile(file: File | undefined) {
    setPreview(null);
    setError(null);
    if (!file) return;
    setBusy(true);
    setFileName(file.name);
    try {
      const sheet = await parseTeacherSheetFile(file);
      if ('error' in sheet) return setError(sheet.error);
      setPreview(buildPreview(sheet, { roster, teacher: d.teacher?.name ?? null, center: d.center?.name ?? null, month: Number(month.slice(5, 7)) }));
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="space-y-4 rounded-2xl border border-line bg-white p-4 shadow-card">
      <div className="flex flex-wrap items-end gap-3">
        <label className="block">
          <span className="mb-1.5 block text-sm font-bold text-gold-700">رفع تقرير المعلم (Excel) لشهر {Number(month.slice(5, 7))} :</span>
          <input type="file" accept=".xlsx,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" className={inputCls} disabled={busy} onChange={(e) => void onFile(e.target.files?.[0])} />
        </label>
        {busy ? <span className="text-sm text-ink-muted">جارٍ القراءة…</span> : null}
      </div>
      <p className="text-xs text-ink-muted">الملف كما عبّأه المعلم بنموذج الأكاديمية، بلا قالب ولا تحضير. يُقرأ على جهازك ويُعرض هنا للمراجعة؛ <b>المعاينة لا تحفظ شيئاً</b> (الحفظ في المرحلة التالية).</p>
      {error ? <p role="alert" className="text-sm font-bold text-bad-fg">{error}</p> : null}

      {preview ? (
        <div className="space-y-3">
          <div className="grid gap-x-8 gap-y-1 text-sm sm:grid-cols-3">
            {[
              ['الملف', fileName],
              ['اسم المحفظ/ـة', preview.header.teacher],
              ['اسم المركز', preview.header.center],
              ['وقت التحفيظ', preview.header.time],
              ['عدد أيام الدوام', preview.header.working_days],
              ['خطة الشهر', preview.header.plan_month],
            ].map(([k, v]) => (
              <div key={String(k)}><span className="font-bold text-gold-700">{k} : </span><span className="font-bold text-navy">{v ?? DASH}</span></div>
            ))}
          </div>
          {preview.headerIssues.length ? (
            <ul className="space-y-1 rounded-xl border border-warn-bd bg-warn-bg px-3 py-2 text-sm text-warn-fg">
              {preview.headerIssues.map((i) => <li key={i.message}>{i.message}</li>)}
            </ul>
          ) : null}
          <div className="flex flex-wrap items-center gap-2">
            {(['all', 'ok', 'warn', 'error'] as const).map((k) => (
              <button key={k} type="button" onClick={() => setFilter(k)} className={`rounded-full border px-3 py-1 text-xs font-bold ${filter === k ? 'border-navy bg-navy text-white' : 'border-line bg-white text-navy'}`}>
                {k === 'all' ? `الكل (${preview.rows.length})` : `${LEVEL[k].label} (${preview.counts[k]})`}
              </button>
            ))}
          </div>
          <div className="overflow-x-auto">
            <table className="w-full min-w-[72rem] border-collapse">
              <thead>
                <tr>
                  {['الصف', 'الاسم في الملف', 'الطالب في الحلقة', 'البرنامج', 'من', 'إلى', 'الصفحات', 'المراجعة', 'الأجزاء', 'الحضور', 'الخطة', 'الملاحظات', 'الحالة'].map((h) => (
                    <th key={h} className={th}>{h}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {shown.map((r, i) => {
                  const [from, to] = rangeCells(r);
                  return (
                    <tr key={r.row} className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
                      <td className={`${td} tabular-nums`}>{r.row}</td>
                      <td className={`${td} text-right font-bold`}>{r.name}{r.status ? <span className="block font-normal text-ink-muted">({r.status})</span> : null}</td>
                      <td className={`${td} text-right`}>
                        {r.match.kind === 'none' ? (
                          <span className="text-bad-fg">غير مطابَق{r.match.suggestions.length ? <span className="block text-ink-muted">أقرب: {r.match.suggestions.map((s) => s.name).join('، ')}</span> : null}</span>
                        ) : (
                          <span className={r.match.kind === 'close' ? 'text-warn-fg' : ''}>{r.match.student.name}</span>
                        )}
                      </td>
                      <td className={td}>{r.program ? PROGRAM_AR[r.program] : r.program_text || DASH}</td>
                      <td className={td}>{from}</td>
                      <td className={td}>{to}</td>
                      <td className={`${td} tabular-nums`}>{num(r.pages)}</td>
                      <td className={`${td} tabular-nums`}>{num(r.review)}</td>
                      <td className={`${td} tabular-nums`}>{num(r.juz)}</td>
                      <td className={`${td} tabular-nums`}>{num(r.attendance)}</td>
                      <td className={`${td} tabular-nums`}>{num(r.plan)}</td>
                      <td className={`${td} text-right`}>{r.notes || DASH}</td>
                      <td className={`${td} text-right`}>
                        <Badge tone={LEVEL[r.level].tone}>{LEVEL[r.level].label}</Badge>
                        {r.issues.length ? (
                          <ul className="mt-1 space-y-0.5">
                            {r.issues.map((x) => <li key={x.message} className={x.level === 'error' ? 'text-bad-fg' : 'text-warn-fg'}>{x.message}</li>)}
                          </ul>
                        ) : null}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        </div>
      ) : null}
    </div>
  );
}
