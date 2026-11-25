'use client';

import { MonthSelect } from '@/components/MonthSelect';
import { PdfDownload } from '@/components/PdfDownload';
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { Badge, btnGhost, btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { parseFollowupFile, type FollowupHeader, type FollowupRow } from '@/lib/import/followup-sheet';
import { courseCells, courseHasBook, headerFields, type CircleExport, type CircleExportRow } from '@/lib/reports/circle-export';
import { useAction } from '@/lib/use-action';

const th = 'border border-navy bg-gold px-2 py-1.5 text-center text-xs font-extrabold text-navy';
const td = 'border border-navy px-2 py-1 text-center text-sm text-navy';

function Row({ r, i, circleId, period, editable, book }: { r: CircleExportRow; i: number; circleId: string; period: string; editable: boolean; book: boolean }) {
  const { busy, error, ready, run } = useAction();
  const c = courseCells(r);
  const [att, setAtt] = useState(String(r.attendance_days));
  const [abs, setAbs] = useState(String(r.absence_days));
  const [surah, setSurah] = useState(r.current_surah ?? '');
  const changed = att !== String(r.attendance_days) || abs !== String(r.absence_days) || surah !== (r.current_surah ?? '');
  return (
    <tr className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
      <td className={td}>{i + 1}</td>
      <td className={`${td} text-right font-bold`}>{c.name}</td>
      <td className={`${td} tabular-nums`}>{c.birth}</td>
      {editable ? (
        <>
          <td className={td}><input aria-label="أيام الحضور" dir="ltr" value={att} onChange={(e) => setAtt(e.target.value)} className={`${inputCls} w-16 text-center`} /></td>
          <td className={td}><input aria-label="أيام الغياب" dir="ltr" value={abs} onChange={(e) => setAbs(e.target.value)} className={`${inputCls} w-16 text-center`} /></td>
          <td className={td}><input aria-label="سورة القراءة الحالية" value={surah} onChange={(e) => setSurah(e.target.value)} className={`${inputCls} w-32`} /></td>
          <td className={td}>
            {changed ? (
              <button type="button" className={btnGhost} disabled={busy || !ready}
                onClick={() => run(() => rpc('set_course_sheet_row', { p_circle: circleId, p_period: period, p_student: r.student_id, p_attendance: att === '' ? null : Number(att), p_absence: abs === '' ? null : Number(abs), p_surah: surah }), { success: 'حُفظ' })}>
                حفظ
              </button>
            ) : null}
            {error ? <span className="block text-xs text-bad-fg">{error}</span> : null}
          </td>
        </>
      ) : (
        <>
          <td className={`${td} tabular-nums`}>{c.attendance}</td>
          <td className={`${td} tabular-nums`}>{c.absence}</td>
          <td className={td}>{c.surah}</td>
        </>
      )}
      {book ? (
        <>
          <td className={td}>{c.pages}</td>
          <td className={`${td} tabular-nums`}>{c.percent}</td>
        </>
      ) : null}
    </tr>
  );
}

interface Preview { rows: { row: number; name: string; status: 'match' | 'ambiguous' | 'not_found' }[] }
const PST = { match: { label: 'مطابق', tone: 'green' }, ambiguous: { label: 'أكثر من طالب بالاسم', tone: 'gold' }, not_found: { label: 'ليس في الدورة', tone: 'red' } } as const;

/** استيراد ملف «سجل المتابعة» كما يرسله المعلم إلى هذه الدورة وهذا الشهر */
function ImportSheet({ circleId, circleName, period, monthLabel }: { circleId: string; circleName: string; period: string; monthLabel: string }) {
  const { busy, error, done, ready, run } = useAction();
  const [parsed, setParsed] = useState<{ header: FollowupHeader; rows: FollowupRow[] } | null>(null);
  const [perr, setPerr] = useState<string | null>(null);
  const [preview, setPreview] = useState<Preview | null>(null);
  const args = (apply: boolean) => ({
    p_circle: circleId, p_period: period,
    p_header: parsed!.header,
    p_rows: parsed!.rows.map((r) => ({ row: r.row, name: r.name, birth_date: r.birth_date, attendance: r.attendance, absence: r.absence, surah: r.surah })),
    p_apply: apply,
  });
  return (
    <details className="rounded-2xl border border-line bg-white p-4 shadow-card">
      <summary className="cursor-pointer text-sm font-bold text-navy">استيراد ملف «سجل المتابعة» من المعلم لشهر {monthLabel}</summary>
      <div className="mt-3 space-y-3 text-sm">
        <p className="text-ink-muted">يُقرأ الملف كما يرسله المعلم: الترويسة تُكتب في الدورة (تاريخ البدء، والأيام، والوقت، والكتاب المقرر) وفي الشهر (الأنشطة والإنجازات، وعدد اللقاءات)، ولكل طالب في الدورة أيام حضوره وغيابه وسورته.</p>
        <input type="file" accept=".xlsx" aria-label="ملف سجل المتابعة" className="text-sm" onChange={async (e) => {
          setPreview(null); setPerr(null); setParsed(null);
          const f = e.target.files?.[0];
          if (!f) return;
          const r = await parseFollowupFile(f);
          if ('error' in r) setPerr(r.error ?? 'تعذّرت قراءة الملف'); else setParsed(r);
        }} />
        {perr ? <Notice kind="error">{perr}</Notice> : null}
        {parsed ? (
          <>
            <div className="grid gap-1 rounded-xl bg-navy-50 p-3 sm:grid-cols-2">
              {([['المعلم', parsed.header.teacher], ['الدورة في الملف', parsed.header.course], ['المركز', parsed.header.center], ['تاريخ البدء', parsed.header.start_date ?? '—'],
                ['الأيام', parsed.header.weekdays.length ? `${parsed.header.weekdays.length} أيام` : '—'], ['الوقت', parsed.header.time_text], ['الكتاب المقرر', parsed.header.curriculum],
                ['الأنشطة والإنجازات', parsed.header.lessons_done], ['عدد اللقاءات', parsed.header.meetings_count], ['الطلاب في الملف', String(parsed.rows.length)]] as [string, string][]).map(([l, v]) => (
                <div key={l}><span className="font-bold text-gold-700">{l} : </span><span className="text-navy">{v || '—'}</span></div>
              ))}
            </div>
            <p className="text-xs text-ink-muted">يُحفظ في دورة «{circleName}» لشهر {monthLabel}. تأكد أن الملف لهذه الدورة وهذا الشهر.</p>
            <div className="flex flex-wrap gap-2">
              <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => run(() => rpc<Preview>('import_course_sheet', args(false)), { onOk: setPreview, refresh: false })}>قارن بطلاب الدورة</button>
              {preview ? <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => run(() => rpc('import_course_sheet', args(true)), { success: 'حُفظ سجل المتابعة', onOk: () => { setParsed(null); setPreview(null); } })}>حفظ</button> : null}
            </div>
            {preview ? (
              <ul className="space-y-1">
                {preview.rows.map((p) => (
                  <li key={p.row} className="flex items-center gap-2"><Badge tone={PST[p.status].tone}>{PST[p.status].label}</Badge> {p.name}</li>
                ))}
              </ul>
            ) : null}
          </>
        ) : null}
        {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
      </div>
    </details>
  );
}

/** تبويب «سجل المتابعة» (D122): ما في ملف المعلم نفسه لشهر يُختار */
export function CourseSheet({ d, circleId, month, editable }: { d: CircleExport; circleId: string; month: string; editable: boolean }) {
  const router = useRouter();
  const { right, left } = headerFields(d);
  const monthLabel = new Date(`${month}-01T00:00:00`).toLocaleDateString('ar', { month: 'long', year: 'numeric' });
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-3">
        <label className="text-sm font-bold text-gold-700">الشهر : <MonthSelect value={month} onChange={(v) => v && router.push(`?tab=sheet&m=${v}`)} className={`${inputCls} ms-1 w-44`} /></label>
        <a className={btnGhost} href={`/report-print/${circleId}?m=${month}`} target="_blank" rel="noreferrer">PDF</a>
        <PdfDownload path={`/report-print/${circleId}?m=${month}`} className={btnGhost} />
        <a className={btnGhost} href={`/reports/export/${circleId}/excel?m=${month}`}>Excel</a>
      </div>
      <div className="rounded-2xl border border-line bg-white p-4 shadow-card">
        <h3 className="mb-3 text-center text-lg font-extrabold text-navy">سجل متابعة الطلاب (قسم الدورات) · {monthLabel}</h3>
        <div className="grid gap-x-8 gap-y-1 text-sm sm:grid-cols-2">
          {[right, left].map((col, k) => (
            <div key={k} className="space-y-1">
              {col.map((f) => <div key={f.label}><span className="font-bold text-gold-700">{f.label} : </span><span className="font-bold text-navy">{f.value}</span></div>)}
            </div>
          ))}
        </div>
        <div className="mt-4 overflow-x-auto">
          <table className="w-full min-w-[40rem] border-collapse">
            <thead>
              <tr><th className={th}>م</th><th className={th}>اسم الطالب</th><th className={th}>تاريخ الميلاد</th><th className={th}>عدد أيام الحضور</th><th className={th}>عدد أيام الغياب</th><th className={th}>سورة القراءة الحالية</th>{editable ? <th className={th} /> : null}{courseHasBook(d) ? <><th className={th}>صفحات الشهر من الكتاب</th><th className={th}>نسبة إنجاز الكتاب</th></> : null}</tr>
            </thead>
            <tbody>{d.rows.map((r, i) => <Row key={`${r.student_id}-${month}`} r={r} i={i} circleId={circleId} period={`${month}-01`} editable={editable} book={courseHasBook(d)} />)}</tbody>
          </table>
          {!d.rows.length ? <p className="mt-3 text-center text-sm text-ink-muted">لا طلاب في الدورة في هذا الشهر.</p> : null}
        </div>
      </div>
      {editable ? <ImportSheet circleId={circleId} circleName={d.circle.name} period={`${month}-01`} monthLabel={monthLabel} /> : null}
    </div>
  );
}
