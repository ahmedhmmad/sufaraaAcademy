import { MonthSelect } from '@/components/MonthSelect';
import { Card, Empty, PageHeader } from '@/components/ui';
import { authenticatedClient, requireSession } from '@/lib/server/session';

import { ExportTable, type ExportCircle } from './ExportTable';

/**
 * تصدير تقارير الحلقات والدورات الشهرية (D80): Excel على نموذج الأكاديمية، و PDF على ورقها الرسمي.
 * القائمة من القاعدة بحسب reports.export: المدير والسكرتير للجميع، مشرف المركز لمركزه، المعلم لحلقاته.
 */
export default async function ReportExportPage({ searchParams }: { searchParams: Promise<{ m?: string; t?: string }> }) {
  const verified = await authenticatedClient();
  const [, sp, result] = await Promise.all([
    requireSession(),
    searchParams,
    verified.user ? verified.supabase.rpc('list_exportable_circles') : null,
  ]);
  const thisMonth = new Date().toISOString().slice(0, 7);
  const m = sp.m && /^\d{4}-(0[1-9]|1[0-2])$/.test(sp.m) ? sp.m : thisMonth;
  const type = sp.t === 'hifz' || sp.t === 'course' ? sp.t : '';
  const { data, error } = result ?? { data: null, error: null };
  if (error) throw new Error(error.message);
  const all = (data ?? []) as ExportCircle[];
  const list = type ? all.filter((c) => c.type === type) : all;
  const label = new Date(`${m}-01T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' });

  return (
    <>
      <PageHeader title="تصدير التقارير" subtitle={`تقارير ${label}: Excel على نموذج الأكاديمية، و PDF على ورقها الرسمي`} />
      <Card>
        <form method="get" className="mb-4 flex flex-wrap items-end gap-2">
          <label className="text-sm">
            <span className="mb-1 block text-ink-muted">الشهر</span>
            <MonthSelect name="m" defaultValue={m} className="h-11 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm" />
          </label>
          <label className="text-sm">
            <span className="mb-1 block text-ink-muted">النوع</span>
            <select name="t" defaultValue={type} className="h-11 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm">
              <option value="">الكل</option>
              <option value="hifz">حلقات التحفيظ</option>
              <option value="course">الدورات</option>
            </select>
          </label>
          <button type="submit" className="inline-flex h-11 items-center rounded-xl border-[1.5px] border-primary-container px-4 text-sm font-bold text-primary-container">
            عرض
          </button>
        </form>
        {list.length ? (
          <ExportTable list={list} m={m} />
        ) : (
          <Empty>لا حلقات متاحة لك للتصدير.</Empty>
        )}
      </Card>
    </>
  );
}
