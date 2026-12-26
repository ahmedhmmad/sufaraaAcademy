import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { can } from '@/lib/me';
import { recentWeeks, weekLabel } from '@/lib/reports/weekly-admin';
import { requireSession } from '@/lib/server/session';
import { NewReport } from './NewReport';

interface Row { id: string; week_start: string; week_end: string; status: 'draft' | 'approved'; works: number; author: string | null }

/** التقرير الإداري الأسبوعي (spec/127): تقرير واحد للأكاديمية في الأسبوع. الصلاحية weekly_report.manage. */
export default async function WeeklyReportsPage() {
  const { supabase, me } = await requireSession();
  if (!can(me, 'weekly_report.manage')) notFound();
  const { data, error } = await supabase.rpc('list_weekly_admin_reports');
  if (error) throw new Error(error.message);
  const rows = (data ?? []) as Row[];
  const today = new Intl.DateTimeFormat('en-CA', { timeZone: 'Africa/Cairo' }).format(new Date());
  const weeks = recentWeeks(today, 12).filter((w) => !rows.some((r) => r.week_start === w));
  const end = (start: string) => new Date(new Date(`${start}T00:00:00Z`).getTime() + 6 * 86400000).toISOString().slice(0, 10);
  return (
    <div className="space-y-6">
      <PageHeader title="التقرير الإداري الأسبوعي" subtitle="أعمال الإدارة في الأسبوع، مع أرقام المراكز من الموقع" />
      {weeks.length ? (
        <Card title="تقرير جديد">
          <NewReport weeks={weeks.map((w) => ({ start: w, label: weekLabel(w, end(w)) }))} />
        </Card>
      ) : null}
      {rows.length ? (
        <Table head={['الأسبوع', 'الأعمال', 'أنشأه', 'الحالة', '']}>
          {rows.map((r) => (
            <tr key={r.id}>
              <td className={`${td} font-bold text-navy`}>{weekLabel(r.week_start, r.week_end)}</td>
              <td className={`${td} tabular-nums`}>{r.works}</td>
              <td className={td}>{r.author ?? '—'}</td>
              <td className={td}><Badge tone={r.status === 'approved' ? 'green' : 'gold'}>{r.status === 'approved' ? 'معتمد' : 'مسودة'}</Badge></td>
              <td className={td}><Link href={`/reports/weekly/${r.id}`} className="font-bold text-gold-700 hover:underline">فتح</Link></td>
            </tr>
          ))}
        </Table>
      ) : (
        <Empty>لا تقارير بعد. اختر الأسبوع وأنشئ أول تقرير.</Empty>
      )}
    </div>
  );
}
