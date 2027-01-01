import Link from 'next/link';
import { KindTag } from '@/components/CircleKind';
import { Badge, Card } from '@/components/ui';
import { isComplete, lastMonth, monthLabel, monthlyHref, tallyCenters, type ReportStatus } from '@/lib/month-reports';
import type { requireSession } from '@/lib/server/session';

type Supabase = Awaited<ReturnType<typeof requireSession>>['supabase'];

/** حال تقارير الشهر المنتهي لمن يعتمدها أو يتابعها؛ وخطأ القراءة لا يُسقط الرئيسية لكنه يُقال */
export async function loadMonthReports(supabase: Supabase, now: Date): Promise<{ month: string; rows: ReportStatus[]; failed: boolean }> {
  const month = lastMonth(now);
  const { data, error } = await supabase.rpc('monthly_report_status', { p_period: `${month}-01` });
  return { month, rows: ((data ?? []) as ReportStatus[]).filter((r) => r.can_manage), failed: !!error };
}

/** spec/141: يرى المشرف والمدير من أرسل ومن لم يرسل، سطر لكل مركز ونوع */
export function MonthReportsCard({ month, rows, failed }: { month: string; rows: ReportStatus[]; failed: boolean }) {
  const list = tallyCenters(rows);
  if (!list.length && !failed) return null;
  const num = (n: number, href: string, strong: string) =>
    n ? <Link prefetch={false} href={href} className={`font-extrabold tabular-nums underline-offset-4 hover:underline ${strong}`}>{n}</Link> : <span className="tabular-nums text-ink-muted">0</span>;
  return (
    <Card title={`تقارير ${monthLabel(month)}`} action={<Link href={`/reports/monthly?m=${month}`} className="text-sm font-bold text-gold-700 hover:underline">فتح التقارير</Link>}>
      {failed ? <p className="text-sm text-bad-fg">تعذّرت قراءة حال التقارير. حدّث الصفحة.</p> : (
        <div className="overflow-x-auto">
          <table className="w-full min-w-[36rem] text-sm">
            <thead>
              <tr className="bg-gold text-navy">
                {['المركز', 'النوع', 'لم يُرسل', 'ينتظر الاعتماد', 'معتمد', ''].map((h, i) => <th key={i} className="px-3 py-2 text-start font-bold">{h}</th>)}
              </tr>
            </thead>
            <tbody>
              {list.map((t, i) => (
                <tr key={`${t.center_id}:${t.type}`} className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
                  <td className="px-3 py-2 font-bold text-navy">{t.center}</td>
                  <td className="px-3 py-2"><KindTag type={t.type} short /></td>
                  <td className="px-3 py-2">{num(t.unsent, monthlyHref(month, t.type, t.center, 'unsent'), 'text-bad-fg')}</td>
                  <td className="px-3 py-2">{num(t.submitted, monthlyHref(month, t.type, t.center, 'submitted'), 'text-gold-700')}</td>
                  <td className="px-3 py-2">{num(t.approved, monthlyHref(month, t.type, t.center, 'approved'), 'text-navy')}</td>
                  <td className="px-3 py-2">
                    {isComplete(t) ? <Badge tone="green">اكتمل</Badge> : t.noRecords ? <span className="text-xs text-ink-muted">بلا تسجيلات: {t.noRecords}</span> : null}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </Card>
  );
}
