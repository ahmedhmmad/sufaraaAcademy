import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { Badge, Card, Empty, PageHeader } from '@/components/ui';
import { countryName } from '@/lib/countries';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { CenterCreateForm } from './CenterCreateForm';

export default async function CentersPage() {
  const { supabase, me } = await requireSession();

  const [{ data: centers }, { data: circles }, { data: students }] = await checkedAll([
    supabase.from('centers').select('id, name, code, country_code, currency, active').order('name'),
    supabase.from('circles').select('id, name, type, center_id, active').eq('active', true).order('name'),
    supabase.from('students').select('home_center_id').eq('status', 'active'),
  ]);

  const studentCount = new Map<string, number>();
  for (const s of students ?? []) studentCount.set(s.home_center_id, (studentCount.get(s.home_center_id) ?? 0) + 1);

  return (
    <>
      <PageHeader title="مراكز الأكاديمية" subtitle="في كل مركز حلقات التحفيظ وحلقات الدورات. كل مركز معزول عن غيره" />
      {can(me, 'centers.manage') ? (
        <div className="mb-5">
          <CenterCreateForm />
        </div>
      ) : null}
      {centers?.length ? (
        <div className="grid gap-5 xl:grid-cols-2">
          {centers.map((c) => {
            const mine = (circles ?? []).filter((x) => x.center_id === c.id);
            const groups = [
              { title: 'حلقات التحفيظ', tone: 'gold' as const, rows: mine.filter((x) => x.type === 'hifz') },
              { title: 'حلقات الدورات', tone: 'navy' as const, rows: mine.filter((x) => x.type === 'course') },
            ];
            return (
              <Card
                key={c.id}
                accent
                title={c.name}
                action={
                  <Link href={`/centers/${c.id}`} className="text-sm font-bold text-primary-container hover:underline">
                    صفحة المركز
                  </Link>
                }
              >
                <div className="mb-4 flex flex-wrap gap-2 text-xs">
                  <Badge tone="gray">
                    {countryName(c.country_code)} · {c.currency}
                  </Badge>
                  <Badge tone="navy">{studentCount.get(c.id) ?? 0} طالباً</Badge>
                  {c.active ? <Badge tone="green">نشط</Badge> : <Badge>موقوف</Badge>}
                </div>
                <div className="grid gap-4 sm:grid-cols-2">
                  {groups.map((g) => (
                    <div key={g.title} className="rounded-xl border border-line bg-navy-50/50 p-3">
                      <div className="mb-2 flex items-center justify-between text-sm font-bold text-primary-container">
                        {g.title}
                        <Badge tone={g.tone}>{g.rows.length}</Badge>
                      </div>
                      {g.rows.length ? (
                        <ul className="space-y-1.5 text-sm">
                          {g.rows.map((x) => (
                            <li key={x.id}>
                              <Link href={`/circles/${x.id}`} className="text-ink hover:text-primary-container hover:underline">
                                {x.name}
                              </Link>
                            </li>
                          ))}
                        </ul>
                      ) : (
                        <p className="text-xs text-ink-muted">لا شيء بعد.</p>
                      )}
                    </div>
                  ))}
                </div>
              </Card>
            );
          })}
        </div>
      ) : (
        <Card>
          <Empty>لا مراكز ظاهرة لك بعد.</Empty>
        </Card>
      )}
    </>
  );
}
