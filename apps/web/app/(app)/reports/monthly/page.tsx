import Link from 'next/link';
import { Badge, Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { MonthlyBuild } from './MonthlyBuild';

interface ReportRow {
  id: string;
  period: string;
  status: string;
  circle: string;
  circle_id: string;
  center: string;
  circle_type: string;
  students: number;
}

/** التقارير الشهرية للحلقات: قائمة الشهر، وإعداد تقرير لحلقة (يُبنى تلقائياً من سجلات الشهر). */
export default async function MonthlyReportsPage({ searchParams }: { searchParams: Promise<{ m?: string }> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  const month = sp.m && /^\d{4}-\d{2}$/.test(sp.m) ? `${sp.m}-01` : `${new Date().toISOString().slice(0, 7)}-01`;
  const [{ data: reports }, { data: circles }] = await checkedAll([
    supabase.rpc('list_monthly_reports', { p_center: null, p_period: month }),
    supabase.from('circles').select('id, name, type, centers(name)').eq('active', true).order('name'),
  ]);
  const list = (reports ?? []) as ReportRow[];
  const haveIds = new Set(list.map((r) => r.circle_id));
  const label = new Date(`${month}T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' });
  return (
    <>
      <PageHeader title="التقارير الشهرية" subtitle={`تقارير حلقات ${label}. تُبنى من أعمال الطلاب المسجَّلة وحضورهم، ثم يضيف المعلم ملاحظاته وتعتمدها الإدارة`} />
      <Card>
        <form method="get" className="mb-4 flex flex-wrap items-end gap-2">
          <label className="text-sm">
            <span className="mb-1 block text-slate-600">الشهر</span>
            <input name="m" type="month" defaultValue={month.slice(0, 7)} className="h-11 rounded-xl border-[1.5px] border-line bg-white px-3 text-sm" />
          </label>
          <button type="submit" className="inline-flex h-11 items-center rounded-xl border-[1.5px] border-primary-container px-4 text-sm font-bold text-primary-container">
            عرض
          </button>
        </form>
        {list.length ? (
          <Table head={['الحلقة', 'المركز', 'الطلاب', 'الحالة', '']}>
            {list.map((r) => (
              <tr key={r.id}>
                <td className={td}>
                  <b className="text-primary-container">{r.circle}</b>
                  <div className="text-xs text-ink-muted">{r.circle_type === 'hifz' ? 'حلقة تحفيظ' : 'دورة'}</div>
                </td>
                <td className={td}>{r.center}</td>
                <td className={`${td} tabular-nums`}>{r.students}</td>
                <td className={td}>
                  <Badge tone={r.status === 'approved' ? 'green' : 'gold'}>{r.status === 'approved' ? 'معتمد' : 'مسودة'}</Badge>
                </td>
                <td className={td}>
                  <Link href={`/reports/monthly/${r.id}`} className="font-bold text-primary-container hover:underline">
                    فتح التقرير
                  </Link>
                </td>
              </tr>
            ))}
          </Table>
        ) : (
          <Empty>لا تقارير لهذا الشهر بعد. اختر حلقة من الأسفل لإعداد تقريرها.</Empty>
        )}
      </Card>
      <div className="mt-5">
        <MonthlyBuild
          month={month}
          circles={(circles ?? []).filter((c) => !haveIds.has(c.id)).map((c) => ({ id: c.id, name: `${c.name} — ${(c.centers as unknown as { name: string } | null)?.name ?? ''}` }))}
        />
      </div>
      {me.profile.full_name ? null : null}
    </>
  );
}
