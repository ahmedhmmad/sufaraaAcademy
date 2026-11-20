import type { Metadata } from 'next';
import { getAcademyContacts, LETTERHEAD_SRC, LetterheadFooter } from '@/components/LetterheadFooter';
import { notFound } from 'next/navigation';
import { loadCourseResults } from '@/app/(app)/circles/[id]/evaluation/load';
import { PrintToolbar } from '@/app/report-print/[circle]/PrintToolbar';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { FitTables } from '@/components/FitTables';

export const metadata: Metadata = { title: 'نتائج الدورة PDF' };

const th = 'border border-navy bg-gold text-navy px-1 py-1 text-center text-[10px] font-extrabold';
const tdc = 'border border-navy px-1 py-1 text-center text-[10px]';
const FIRST = 16;
const REST = 22;
const STATUS: Record<string, string> = { open: 'الرصد مفتوح', in_review: 'قيد الاعتماد', approved: 'معتمدة' };

// نتائج الدورة على ورق الأكاديمية (4C): الطلاب × المكوّنات والمجموع والتقدير، و«معتمد من» (D88)
export default async function CourseResultsPrint({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ auto?: string }> }) {
  const contacts = await getAcademyContacts();
  const { id } = await params;
  const sp = await searchParams;
  if (!UUID_RE.test(id)) notFound();
  const { supabase } = await requireSession();
  const d = await loadCourseResults(supabase, id);
  if (!d) notFound();
  const pages = [d.students.slice(0, FIRST)];
  for (let i = FIRST; i < d.students.length; i += REST) pages.push(d.students.slice(i, i + REST));

  return (
    <div className="report-print bg-navy-100 print:bg-white">
      <style>{`
        @page { size: A4; margin: 0; }
        @media print { html, body { background: #fff !important; margin: 0; } }
        .report-print * { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
        .page { position: relative; width: 210mm; height: 297mm; overflow: hidden; background: #fff; break-after: page; page-break-after: always; }
        .page:last-child { break-after: auto; page-break-after: auto; }
        @media screen { .page { margin: 16px auto; box-shadow: 0 6px 24px rgba(15,35,82,.18); } }
        .page > .lh { position: absolute; inset: 0; width: 100%; height: 100%; }
        .page > .safe { position: absolute; top: 70mm; bottom: 31mm; right: 15mm; left: 15mm; }
      `}</style>
      <FitTables />
      <PrintToolbar auto={sp.auto === '1'} fileName={`نتائج ${d.course.title}`} />
      {pages.map((rows, p) => {
        const offset = p === 0 ? 0 : FIRST + (p - 1) * REST;
        return (
          <section key={p} className="page">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={LETTERHEAD_SRC} alt="" className="lh lh-bg" />
            <LetterheadFooter contacts={contacts} />
            <div className="safe flex flex-col text-[11px] text-ink">
              {p === 0 ? (
                <>
                  <h1 className="mb-2 text-center text-[16px] font-extrabold text-navy">نتائج الدورة: {d.course.title}</h1>
                  <div className="mb-2 grid grid-cols-2 gap-x-6 font-bold leading-6">
                    {(
                      [
                        ['المركز', d.center],
                        ['درجة النجاح', String(d.course.pass_mark)],
                        ['الحالة', STATUS[d.course.results_status] ?? d.course.results_status],
                        ['معتمد من', d.approved_by || '—'],
                      ] as const
                    ).map(([k, v]) => (
                      <p key={k}>
                        <span className="text-gold-700">{k} : </span>
                        <span className="text-navy">{v}</span>
                      </p>
                    ))}
                  </div>
                </>
              ) : (
                <p className="mb-2 text-center text-[12px] font-bold text-navy">تابع نتائج {d.course.title}</p>
              )}
              <table className="rtable w-full border-collapse">
                <thead>
                  <tr>
                    <th className={th}>م</th>
                    <th className={th}>اسم الطالب</th>
                    {d.assessments.map((a) => (
                      <th key={a.id} className={th}>
                        {a.title} (من {a.max_score})
                      </th>
                    ))}
                    <th className={th}>المجموع</th>
                    <th className={th}>التقدير</th>
                  </tr>
                </thead>
                <tbody>
                  {rows.map((s, i) => (
                    <tr key={s.id} className={(offset + i) % 2 ? 'bg-navy-50/90' : 'bg-white/75'}>
                      <td className={tdc}>{offset + i + 1}</td>
                      <td className={`${tdc} text-right font-bold`}>{s.name}</td>
                      {d.assessments.map((a) => (
                        <td key={a.id} className={`${tdc} tabular-nums`}>
                          {s.grades[a.id] ?? '—'}
                        </td>
                      ))}
                      <td className={`${tdc} font-bold tabular-nums`}>{s.final_score ?? '—'}</td>
                      <td className={tdc}>{s.grade ?? '—'}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
              <p className="mt-auto pt-1 text-center text-[9px] text-ink-muted">
                صفحة {p + 1} من {pages.length}
              </p>
            </div>
          </section>
        );
      })}
    </div>
  );
}
