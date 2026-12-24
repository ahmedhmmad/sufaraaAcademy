import { MonthSelect } from '@/components/MonthSelect';
import { PdfDownload } from '@/components/PdfDownload';
import { Card, Empty, PageHeader } from '@/components/ui';
import { allReportsPath, filterCircles, type MonthExportCircle } from '@/lib/reports/all-reports';
import { authenticatedClient, requireSession } from '@/lib/server/session';

import { ExportTable } from './ExportTable';

const select = 'h-11 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm';

/**
 * تصدير تقارير الحلقات والدورات الشهرية (D80): Excel على نموذج الأكاديمية، و PDF على ورقها الرسمي،
 * وكل تقارير الشهر في ملف PDF واحد (D284). القائمة من القاعدة بحسب reports.export: المدير والسكرتير للجميع،
 * مشرف المركز لمركزه، المعلم لحلقاته؛ ومعها الموقوفة التي لها بيانات في الشهر المختار.
 */
export default async function ReportExportPage({ searchParams }: { searchParams: Promise<{ m?: string; t?: string; c?: string }> }) {
  const sp = await searchParams;
  const thisMonth = new Date().toISOString().slice(0, 7);
  const m = sp.m && /^\d{4}-(0[1-9]|1[0-2])$/.test(sp.m) ? sp.m : thisMonth;
  const type = sp.t === 'hifz' || sp.t === 'course' ? sp.t : '';
  const verified = await authenticatedClient();
  const [, result] = await Promise.all([
    requireSession(),
    verified.user ? verified.supabase.rpc('month_export_circles', { p_period: `${m}-01` }) : null,
  ]);
  const { data, error } = result ?? { data: null, error: null };
  if (error) throw new Error(error.message);
  const all = (data ?? []) as MonthExportCircle[];
  const centers = [...new Map(all.map((c) => [c.center_id, c.center])).entries()];
  // مركز لا حلقات له في هذا الشهر (بعد تغيير الشهر) لا يُخفي القائمة كلها
  const center = sp.c && centers.some(([id]) => id === sp.c) ? sp.c : '';
  const list = filterCircles(all, { type, center });
  const ready = list.filter((c) => c.has_data).length;
  const path = allReportsPath({ m, type, center });
  const label = new Date(`${m}-01T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' });

  return (
    <>
      <PageHeader title="تصدير التقارير" subtitle={`تقارير ${label}: Excel على نموذج الأكاديمية، و PDF على ورقها الرسمي`} />
      <Card>
        <form method="get" className="mb-4 flex flex-wrap items-end gap-2">
          <label className="text-sm">
            <span className="mb-1 block text-ink-muted">الشهر</span>
            <MonthSelect name="m" defaultValue={m} className={select} />
          </label>
          {centers.length > 1 ? (
            <label className="text-sm">
              <span className="mb-1 block text-ink-muted">المركز</span>
              <select name="c" defaultValue={center} className={select}>
                <option value="">كل المراكز</option>
                {centers.map(([id, name]) => <option key={id} value={id}>{name}</option>)}
              </select>
            </label>
          ) : null}
          <label className="text-sm">
            <span className="mb-1 block text-ink-muted">النوع</span>
            <select name="t" defaultValue={type} className={select}>
              <option value="">الكل</option>
              <option value="hifz">حلقات التحفيظ</option>
              <option value="course">الدورات</option>
            </select>
          </label>
          <button type="submit" className="inline-flex h-11 items-center rounded-xl border-[1.5px] border-primary-container px-4 text-sm font-bold text-primary-container">
            عرض
          </button>
        </form>
        {ready ? (
          <div className="mb-4 flex flex-wrap items-center gap-3 rounded-xl border border-gold/60 bg-gold-soft px-4 py-3">
            <p className="min-w-60 flex-1 text-sm text-navy">
              <b className="block">كل تقارير {label} في ملف واحد</b>
              <span className="text-ink-muted">
                {ready === list.length ? `عدد التقارير ${ready}` : `عدد التقارير ${ready} من ${list.length}، والباقي بلا بيانات في الشهر ويُذكر في الفهرس`}. قد يستغرق إنشاء الملف دقيقة أو أكثر.
              </span>
            </p>
            <PdfDownload key={path} path={path} label="تنزيل كل التقارير PDF" />
            <a href={`${path}&auto=1`} target="_blank" rel="noopener" className="inline-flex h-11 items-center rounded-xl border-[1.5px] border-navy bg-white px-4 text-sm font-bold text-navy">
              طباعة الكل
            </a>
          </div>
        ) : null}
        {list.length ? (
          <ExportTable list={list} m={m} />
        ) : (
          <Empty>لا حلقات متاحة لك للتصدير.</Empty>
        )}
      </Card>
    </>
  );
}
