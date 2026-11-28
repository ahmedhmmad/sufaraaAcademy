import { PdfDownload } from '@/components/PdfDownload';
import { TableExport } from '@/components/TableExport';
import { MonthSelect } from '@/components/MonthSelect';
import { KindTag } from '@/components/CircleKind';
import { Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { requireSession } from '@/lib/server/session';

interface ExportCircle {
  id: string;
  name: string;
  type: 'hifz' | 'course';
  center: string;
  teacher: string | null;
}

/**
 * تصدير تقارير الحلقات والدورات الشهرية (D80): Excel على نموذج الأكاديمية، و PDF على ورقها الرسمي.
 * القائمة من القاعدة بحسب reports.export: المدير والسكرتير للجميع، مشرف المركز لمركزه، المعلم لحلقاته.
 */
export default async function ReportExportPage({ searchParams }: { searchParams: Promise<{ m?: string; t?: string }> }) {
  const sp = await searchParams;
  const { supabase } = await requireSession();
  const thisMonth = new Date().toISOString().slice(0, 7);
  const m = sp.m && /^\d{4}-(0[1-9]|1[0-2])$/.test(sp.m) ? sp.m : thisMonth;
  const type = sp.t === 'hifz' || sp.t === 'course' ? sp.t : '';
  const { data, error } = await supabase.rpc('list_exportable_circles');
  if (error) throw new Error(error.message);
  const all = (data ?? []) as ExportCircle[];
  const list = type ? all.filter((c) => c.type === type) : all;
  const label = new Date(`${m}-01T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' });
  const link = 'inline-flex h-9 items-center rounded-lg px-3 text-xs font-bold';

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
          <Table head={['الحلقة أو الدورة', 'المركز', 'المحفظ / المعلم', 'تصدير', 'كشف بيانات الطلاب']}>
            {list.map((c) => (
              <tr key={c.id}>
                <td className={td}>
                  <b className="text-primary-container">{c.name}</b>
                  <div className="mt-1">
                    <KindTag type={c.type} />
                  </div>
                </td>
                <td className={td}>{c.center}</td>
                <td className={td}>{c.teacher ?? '—'}</td>
                <td className={td}>
                  <div className="flex flex-wrap gap-2">
                    <a href={`/reports/export/${c.id}/excel?m=${m}`} className={`${link} bg-[#1d6f42] text-white`}>
                      Excel
                    </a>
                    <a href={`/report-print/${c.id}?m=${m}&auto=1`} target="_blank" rel="noopener" className={`${link} bg-[#b3261e] text-white`}>
                      PDF
                    </a>
                    <PdfDownload path={`/report-print/${c.id}?m=${m}`} label="تنزيل PDF" className={`${link} bg-navy text-white disabled:opacity-60`} />
                  </div>
                </td>
                <td className={td}>
                  <TableExport report="students-roster" params={{ circle: c.id }} />
                </td>
              </tr>
            ))}
          </Table>
        ) : (
          <Empty>لا حلقات متاحة لك للتصدير.</Empty>
        )}
      </Card>
    </>
  );
}
