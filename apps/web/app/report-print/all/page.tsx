import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { FitTables } from '@/components/FitTables';
import { getAcademyContacts, LETTERHEAD_SRC, LetterheadFooter } from '@/components/LetterheadFooter';
import { allReportsFileBase, buildIndex, filterCircles, KIND_REPORTS, mapLimit, type MonthExportCircle } from '@/lib/reports/all-reports';
import { monthParam, reportTitle, type CircleExport } from '@/lib/reports/circle-export';
import { withMonthActivities } from '@/lib/server/month-activities';
import { requireSession } from '@/lib/server/session';
import { CircleReportPages, reportPageCount, ReportSheetStyles } from '../[circle]/CircleReportSheet';
import { PrintToolbar } from '../[circle]/PrintToolbar';

export const metadata: Metadata = { title: 'كل تقارير الشهر PDF' };

const PARALLEL = 6;

// كل تقارير الشهر لحلقات التحفيظ أو للدورات (ملفان لا يُخلطان) في ملف واحد (D284، spec/122): فهرس، ثم تقرير كل حلقة بشكله المعتاد (D80) في صفحات مستقلة.
//   /report-print/all?m=2026-10&t=hifz|course&c=<مركز>&auto=1
// الصلاحية من القاعدة (reports.export). وتعذّر تقرير واحد يُفشل الملف كله فلا يخرج ناقصاً بصمت.
export default async function AllReportsPrint({ searchParams }: { searchParams: Promise<{ m?: string; t?: string; c?: string; auto?: string }> }) {
  const sp = await searchParams;
  const period = monthParam(sp.m);
  if (!period) notFound();
  const type = sp.t === 'course' ? 'course' : 'hifz';
  const { supabase } = await requireSession();
  const [{ data, error }, contacts] = await Promise.all([supabase.rpc('month_export_circles', { p_period: period }), getAcademyContacts()]);
  if (error) throw new Error(error.message);
  const circles = filterCircles((data ?? []) as MonthExportCircle[], { type, center: sp.c });
  if (!circles.length) notFound();

  const reports = await mapLimit(circles.filter((c) => c.has_data), PARALLEL, async (c) => {
    const res = await supabase.rpc('get_circle_month_export', { p_circle: c.id, p_period: period });
    if (res.error || !res.data) throw new Error(`${c.name}: ${res.error?.message ?? 'not_found'}`);
    return withMonthActivities(supabase, res.data as CircleExport);
  });
  const index = buildIndex(circles, new Map(reports.map((d) => [d.circle.id, reportPageCount(d)])));
  const pageOf = new Map(index.flat().map((r) => [r.circle.id, r.page]));
  const title = `${KIND_REPORTS[type]} — ${reportTitle(period)}`;
  const center = sp.c ? circles[0]!.center : null;
  const th = 'border border-navy bg-gold px-1 py-1.5 text-center font-extrabold text-navy';
  const td = 'border border-navy px-1 text-center text-navy';

  return (
    <div className="report-print bg-navy-100 print:bg-white">
      <ReportSheetStyles />
      <FitTables />
      <PrintToolbar auto={sp.auto === '1'} fileName={allReportsFileBase({ m: period.slice(0, 7), type, center })} />
      <div data-fit>
        {index.map((rows, p) => {
          const offset = index.slice(0, p).reduce((n, x) => n + x.length, 0);
          return (
            <section key={p} className="page">
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img src={LETTERHEAD_SRC} alt="" className="lh" />
              <LetterheadFooter contacts={contacts} />
              <div className="safe flex flex-col text-[11px] text-ink">
                <h1 className="mb-1 text-center text-[16px] font-extrabold text-navy">فهرس {title}</h1>
                {p === 0 ? (
                  <p className="mb-2 text-center font-bold">
                    <span className="text-gold-700">عدد التقارير : </span>
                    <span className="text-navy">{reports.length}</span>
                    {circles.length > reports.length ? (
                      <>
                        <span className="ms-6 text-gold-700">بلا بيانات : </span>
                        <span className="text-navy">{circles.length - reports.length}</span>
                      </>
                    ) : null}
                    {center ? (
                      <>
                        <span className="ms-6 text-gold-700">المركز : </span>
                        <span className="text-navy">{center}</span>
                      </>
                    ) : null}
                  </p>
                ) : null}
                <table className="rtable data w-full border-collapse">
                  <thead>
                    <tr>
                      {['م', type === 'course' ? 'الدورة' : 'الحلقة', 'المركز', type === 'course' ? 'المعلم/ـة' : 'المحفظ/ـة', 'صفحة الملف'].map((h) => (
                        <th key={h} className={th}>{h}</th>
                      ))}
                    </tr>
                  </thead>
                  <tbody>
                    {rows.map(({ circle: c, page }, i) => (
                      <tr key={c.id} className={(offset + i) % 2 ? 'row bg-navy-50/90' : 'row bg-white/75'}>
                        <td className={td}>{offset + i + 1}</td>
                        <td className={td}>{c.name}{c.active ? '' : ' (موقوفة)'}</td>
                        <td className={td}>{c.center}</td>
                        <td className={td}>{c.teacher ?? '—'}</td>
                        <td className={`${td} tabular-nums`}>{page ?? 'بلا بيانات'}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
                <p className="mt-auto pt-1 text-center text-[9px] text-ink-muted">صفحة الملف {p + 1}</p>
              </div>
            </section>
          );
        })}
      </div>
      {reports.map((d) => (
        <div key={d.circle.id} data-fit>
          <CircleReportPages d={d} contacts={contacts} filePage={pageOf.get(d.circle.id) ?? undefined} />
        </div>
      ))}
    </div>
  );
}
