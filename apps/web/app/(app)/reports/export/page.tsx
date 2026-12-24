import { AutoSubmitForm } from '@/components/AutoSubmitForm';
import { KindTabs, pickKind } from '@/components/CircleKind';
import { MonthSelect } from '@/components/MonthSelect';
import { PdfDownload } from '@/components/PdfDownload';
import { Card, Empty, PageHeader } from '@/components/ui';
import { allReportsPath, filterCircles, KIND_REPORTS, type MonthExportCircle } from '@/lib/reports/all-reports';
import { authenticatedClient, requireSession } from '@/lib/server/session';

import { ExportTable } from './ExportTable';

const select = 'h-11 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm';

/**
 * تصدير تقارير الحلقات والدورات الشهرية (D80): Excel على نموذج الأكاديمية، و PDF على ورقها الرسمي،
 * وكل تقارير الشهر في ملف PDF واحد لحلقات التحفيظ وآخر للدورات (D284). القائمة من القاعدة بحسب reports.export: المدير والسكرتير للجميع،
 * مشرف المركز لمركزه، المعلم لحلقاته؛ ومعها الموقوفة التي لها بيانات في الشهر المختار.
 */
export default async function ReportExportPage({ searchParams }: { searchParams: Promise<{ m?: string; t?: string; c?: string }> }) {
  const sp = await searchParams;
  const thisMonth = new Date().toISOString().slice(0, 7);
  const m = sp.m && /^\d{4}-(0[1-9]|1[0-2])$/.test(sp.m) ? sp.m : thisMonth;
  const verified = await authenticatedClient();
  const [, result] = await Promise.all([
    requireSession(),
    verified.user ? verified.supabase.rpc('month_export_circles', { p_period: `${m}-01` }) : null,
  ]);
  const { data, error } = result ?? { data: null, error: null };
  if (error) throw new Error(error.message);
  const all = (data ?? []) as MonthExportCircle[];
  const type = pickKind(sp.t, all.map((c) => c.type));
  const centers = [...new Map(all.map((c) => [c.center_id, c.center])).entries()];
  // مركز لا حلقات له في هذا الشهر (بعد تغيير الشهر) لا يُخفي القائمة كلها
  const center = sp.c && centers.some(([id]) => id === sp.c) ? sp.c : '';
  const inCenter = filterCircles(all, { center });
  const list = filterCircles(inCenter, { type });
  // العدد هو التقارير الفعلية (حلقات لها بيانات في الشهر)، لا كل الحلقات
  const count = (k: string) => inCenter.filter((c) => c.type === k && c.has_data).length;
  const ready = count(type);
  const missing = list.length - ready;
  const path = allReportsPath({ m, type, center });
  const label = new Date(`${m}-01T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' });

  return (
    <>
      <PageHeader title="تصدير التقارير" subtitle={`تقارير ${label}: Excel على نموذج الأكاديمية، و PDF على ورقها الرسمي`} />
      <div className="mb-4">
        <KindTabs base="/reports/export" query={{ m, c: center }} current={type} counts={{ hifz: count('hifz'), course: count('course') }} />
      </div>
      <Card>
        <AutoSubmitForm key={`${m}|${center}|${type}`} action="/reports/export" className="mb-4 flex flex-wrap items-end gap-2">
          <input type="hidden" name="t" value={type} />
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
        </AutoSubmitForm>
        {ready ? (
          <div className="mb-4 flex flex-wrap items-center gap-3 rounded-xl border border-gold/60 bg-gold-soft px-4 py-3">
            <p className="min-w-60 flex-1 text-sm text-navy">
              <b className="block">{KIND_REPORTS[type]}، {label}: <span className="tabular-nums">{ready}</span></b>
              <span className="text-ink-muted">
                {missing ? `وبلا بيانات في هذا الشهر: ${missing}، تُذكر في الفهرس ولا تُطبع. ` : ''}كلها في ملف واحد، وقد يستغرق إنشاء الملف دقيقة أو أكثر.
              </span>
            </p>
            <PdfDownload key={path} path={path} label={type === 'course' ? 'تنزيل تقارير الدورات PDF' : 'تنزيل تقارير الحلقات PDF'} />
            <a href={`${path}&auto=1`} target="_blank" rel="noopener" className="inline-flex h-11 items-center rounded-xl border-[1.5px] border-navy bg-white px-4 text-sm font-bold text-navy">
              طباعة الكل
            </a>
          </div>
        ) : list.length ? (
          <p className="mb-4 rounded-xl border border-line bg-paper px-4 py-3 text-sm text-ink-muted">لا بيانات مسجَّلة في {label} لأيٍّ من {type === 'course' ? 'الدورات' : 'حلقات التحفيظ'} المعروضة.</p>
        ) : null}
        {list.length ? (
          <ExportTable list={list} m={m} />
        ) : (
          <Empty>{type === 'course' ? 'لا دورات متاحة لك للتصدير.' : 'لا حلقات متاحة لك للتصدير.'}</Empty>
        )}
      </Card>
    </>
  );
}
