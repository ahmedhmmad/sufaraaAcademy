import { Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { requireSession } from '@/lib/server/session';

interface Slip { year: number; month: number; currency: string; status: string; base: number; allowances: number; bonuses: number; deductions: number; advance: number; net: number }

/** كشف راتب الموظف: يرى كشفه فقط (AC-9.8) */
export default async function MyPayslips() {
  const { supabase } = await requireSession();
  const { data, error } = await supabase.rpc('my_payslips');
  if (error) throw new Error(error.message);
  const rows = (data ?? []) as Slip[];
  return (
    <>
      <PageHeader title="كشف راتبي" subtitle="رواتبك المعتمدة" />
      <Card>
        {rows.length ? (
          <Table head={['الشهر', 'الأساسي', 'البدلات', 'مكافأة', 'خصم', 'قسط سلفة', 'الصافي', 'الحالة']}>
            {rows.map((r) => (
              <tr key={`${r.year}-${r.month}-${r.currency}`}>
                <td className={td}>{r.year}-{r.month}</td>
                <td className={td}>{r.base}</td>
                <td className={td}>{r.allowances}</td>
                <td className={td}>{r.bonuses}</td>
                <td className={td}>{r.deductions}</td>
                <td className={td}>{r.advance}</td>
                <td className={`${td} font-bold`}>{r.net} {r.currency}</td>
                <td className={td}>{r.status === 'paid' ? 'مصروف' : 'بانتظار الصرف'}</td>
              </tr>
            ))}
          </Table>
        ) : (
          <Empty>لا كشوف بعد.</Empty>
        )}
      </Card>
    </>
  );
}
