import { PdfDownload } from '@/components/PdfDownload';
import { Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { requireSession } from '@/lib/server/session';

interface Slip { year: number; month: number; currency: string; status: string; base: number; allowances: number; bonuses: number; deductions: number; advance: number; net: number }

/** كشف راتب الموظف: يرى كشفه فقط (AC-9.8) */
interface Statement { id: string; center_name: string; period: string; line_id: string; status: string }

export default async function MyPayslips() {
  const { supabase } = await requireSession();
  const [{ data, error }, { data: statements, error: statementError }] = await Promise.all([
    supabase.rpc('my_payslips'), supabase.rpc('finance_my_payslips'),
  ]);
  if (statementError) throw new Error(statementError.message);
  const books = (statements ?? []) as Statement[];
  if (error) throw new Error(error.message);
  const rows = (data ?? []) as Slip[];
  return (
    <>
      <PageHeader title="كشف راتبي" subtitle="رواتبك المعتمدة" />
      {books.length ? <Card title="بيانات الرواتب المعتمدة">
        <Table head={['المركز', 'الشهر', 'الحالة', 'البيان']}>
          {books.map((b) => {
            const path = `/payroll-print?book=${b.id}&employee=${b.line_id}`;
            return <tr key={b.id}>
              <td className={td}>{b.center_name}</td><td className={td}>{b.period.slice(0, 7)}</td>
              <td className={td}>{b.status === 'paid' ? 'مصروف' : 'بانتظار الصرف'}</td>
              <td className={td}><a href={path} className="me-2 font-bold underline">عرض البيان</a><PdfDownload path={path} label="تنزيل" /></td>
            </tr>;
          })}
        </Table>
      </Card> : null}
      {rows.length || !books.length ? <Card>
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
      </Card> : null}
    </>
  );
}
