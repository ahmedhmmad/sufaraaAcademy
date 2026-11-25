import type { Metadata } from 'next';
import { getAcademyContacts, LETTERHEAD_SRC, LetterheadFooter } from '@/components/LetterheadFooter';
import { notFound } from 'next/navigation';
import { loadCourseSheet } from '@/app/(app)/circles/[id]/evaluation/load';
import { PrintToolbar } from '@/app/report-print/[circle]/PrintToolbar';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { FitTables } from '@/components/FitTables';
import { directorTitle, dmy, phone00, sheetHeading, teacherTitle } from '@/lib/reports/course-sheet';

export const metadata: Metadata = { title: 'كشف الدورة PDF' };

const th = 'border border-navy bg-gold text-navy px-1 py-1 text-center text-[10px] font-extrabold';
const tdc = 'border border-navy px-1 py-1 text-center text-[10px]';
// ارتفاعات تقديرية بالمليمتر للمنطقة الآمنة (196mm): يُقرَّر عدد الصفحات من عدد الطلاب وأعضاء اللجنة، فتكفي صفحة واحدة ما أمكن
const AVAIL = 196;
const ROW = 6.6;
const HEAD = 20; // العنوان وسطور التواريخ والمدير والمدرس
const TH = 9; // رأس الجدول
const FOOT = 5; // ترقيم الصفحة
const CONT = 8; // عنوان «تابع» في الصفحات التالية

// كشف الدورة على ورق الأكاديمية (D168): الترويسة، وجدول الطلاب بالعلامة النظرية وتقدير اللجنة، وأعضاء اللجنة للتوقيع، والملاحظات
export default async function CourseResultsPrint({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ auto?: string }> }) {
  const contacts = await getAcademyContacts();
  const { id } = await params;
  const sp = await searchParams;
  if (!UUID_RE.test(id)) notFound();
  const { supabase } = await requireSession();
  const d = await loadCourseSheet(supabase, id);
  if (!d) notFound();
  const tail = 6 + Math.max(1, Math.ceil(d.committee.length / 4)) * 20 + 6 + 3 * 7; // أعضاء اللجنة والملاحظات
  const tailRows = Math.ceil(tail / ROW);
  const firstCap = Math.floor((AVAIL - HEAD - TH - FOOT) / ROW);
  const restCap = Math.floor((AVAIL - CONT - TH - FOOT) / ROW);
  const FIRST = firstCap;
  const REST = restCap;
  const pages: (typeof d.students)[] = [d.students.slice(0, FIRST)];
  for (let i = FIRST; i < d.students.length; i += REST) pages.push(d.students.slice(i, i + REST));
  // الصفحة الأخيرة تتسع للتوقيعات والملاحظات بعد صفوفها، وإلا تُضاف صفحة لها
  const lastCap = pages.length === 1 ? firstCap : restCap;
  if (pages[pages.length - 1]!.length > lastCap - tailRows) pages.push([]);
  const noteLines = d.course.committee_notes ? d.course.committee_notes.split('\n').slice(0, 3) : [];
  const year = new Date().getFullYear();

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
      <PrintToolbar auto={sp.auto === '1'} fileName={`كشف ${d.course.title}`} />
      {pages.map((rows, p) => {
        const offset = p === 0 ? 0 : FIRST + (p - 1) * REST;
        const last = p === pages.length - 1;
        return (
          <section key={p} className="page">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={LETTERHEAD_SRC} alt="" className="lh lh-bg" />
            <LetterheadFooter contacts={contacts} />
            <div className="safe flex flex-col text-[11px] text-ink">
              {p === 0 ? (
                <>
                  <h1 className="mb-2 text-center text-[15px] font-extrabold text-navy">{sheetHeading(d, year)}</h1>
                  <div className="mb-2 grid grid-cols-2 gap-x-6 font-bold leading-6">
                    {(
                      [
                        ['تاريخ بداية الدورة', dmy(d.course.start_date) || '—'],
                        ['تاريخ نهاية الدورة', dmy(d.course.end_date) || '—'],
                        [directorTitle(d.director?.gender), d.director?.name ?? '—'],
                        [teacherTitle(d.teacher?.gender), d.teacher?.name ?? '—'],
                      ] as const
                    ).map(([k, v]) => (
                      <p key={k}>
                        <span className="text-gold-700">{k} : </span>
                        <span className="text-navy">{v}</span>
                      </p>
                    ))}
                  </div>
                </>
              ) : rows.length ? (
                <p className="mb-2 text-center text-[12px] font-bold text-navy">تابع {sheetHeading(d, year)}</p>
              ) : null}
              {rows.length ? (
                <table className="rtable w-full border-collapse">
                  <thead>
                    <tr>
                      {['م', 'اسم الطالب', 'تاريخ الميلاد', 'مكان الميلاد', 'رقم الجوال', 'العلامة النظرية', 'التقدير', 'الملاحظات'].map((h) => (
                        <th key={h} className={th}>
                          {h}
                        </th>
                      ))}
                    </tr>
                  </thead>
                  <tbody>
                    {rows.map((s, i) => (
                      <tr key={s.id} className={(offset + i) % 2 ? 'bg-navy-50/90' : 'bg-white/75'}>
                        <td className={tdc}>{offset + i + 1}</td>
                        <td className={`${tdc} text-right font-bold`}>{s.name}</td>
                        <td className={`${tdc} tabular-nums`}>{dmy(s.birth_date)}</td>
                        <td className={tdc}>{s.birth_place ?? ''}</td>
                        <td className={`${tdc} tabular-nums`}>{phone00(s.phone)}</td>
                        <td className={`${tdc} font-bold tabular-nums`}>{s.theory_mark ?? ''}</td>
                        <td className={tdc}>{s.committee_grade ?? ''}</td>
                        <td className={tdc}>{s.notes ?? ''}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              ) : null}
              {last ? (
                <>
                  <p className="mt-4 font-extrabold text-gold-700">أعضاء اللجنة :</p>
                  <div className="mt-1 grid grid-cols-4 gap-x-3 text-center">
                    {d.committee.map((m, i) => (
                      <div key={i} className="mb-1 h-[20mm]">
                        <p className="font-extrabold leading-tight text-gold-700">{m.title}</p>
                        <p className="font-bold leading-tight text-navy">{m.name}</p>
                      </div>
                    ))}
                  </div>
                  <p className="mt-2 font-extrabold text-gold-700">الملاحظات :</p>
                  {[0, 1, 2].map((i) => (
                    <p key={i} className="mt-1 h-[7mm] border-b border-dotted border-navy font-bold leading-[7mm] text-navy">
                      {noteLines[i] ?? ''}
                    </p>
                  ))}
                </>
              ) : null}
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
