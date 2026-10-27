import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { Badge, Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { countryName } from '@/lib/countries';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { CenterCreateForm } from './CenterCreateForm';

export default async function CentersPage() {
  const { supabase, me } = await requireSession();

  const [{ data: centers }, { data: circles }, { data: students }] = await checkedAll([
    supabase.from('centers').select('id, name, code, country_code, currency, timezone, active').order('name'),
    supabase.from('circles').select('center_id').eq('active', true),
    supabase.from('students').select('home_center_id').eq('status', 'active'),
  ]);

  const tally = (rows: { [k: string]: string }[] | null, key: string) => {
    const m = new Map<string, number>();
    for (const r of rows ?? []) m.set(r[key]!, (m.get(r[key]!) ?? 0) + 1);
    return m;
  };
  const circleCount = tally(circles as never, 'center_id');
  const studentCount = tally(students as never, 'home_center_id');

  return (
    <>
      <PageHeader
        title="المراكز"
        subtitle="كل مركز معزول عن غيره: لا يرى أحد إلا مراكز صلاحياته"
      />
      {can(me, 'centers.manage') ? <div className="mb-5"><CenterCreateForm /></div> : null}
      <Card>
        {centers?.length ? (
          <Table head={['المركز', 'الرمز', 'البلد والعملة', 'الحلقات', 'الطلاب', 'الحالة']}>
            {centers.map((c) => (
              <tr key={c.id}>
                <td className={td}>
                  <Link href={`/centers/${c.id}`} className="font-medium text-navy underline-offset-2 hover:underline">
                    {c.name}
                  </Link>
                </td>
                <td className={td} dir="ltr">
                  <span className="font-mono text-xs">{c.code}</span>
                </td>
                <td className={td}>
                  {countryName(c.country_code)} <span className="text-slate-500">({c.currency})</span>
                </td>
                <td className={`${td} tabular-nums`}>{circleCount.get(c.id) ?? 0}</td>
                <td className={`${td} tabular-nums`}>{studentCount.get(c.id) ?? 0}</td>
                <td className={td}>{c.active ? <Badge tone="green">نشط</Badge> : <Badge>موقوف</Badge>}</td>
              </tr>
            ))}
          </Table>
        ) : (
          <Empty>لا مراكز ظاهرة لك بعد.</Empty>
        )}
      </Card>
    </>
  );
}
