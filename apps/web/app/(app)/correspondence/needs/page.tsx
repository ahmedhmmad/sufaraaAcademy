import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { REQUEST_STATUS } from '@/lib/labels';
import { requireSession } from '@/lib/server/session';
import { RequestForm } from './NeedsForms';

interface Req {
  id: string;
  number: string;
  center_id: string;
  requester_id: string;
  title: string;
  priority: string;
  status: string;
  estimated_total: number | null;
  approved_total: number | null;
  created_at: string;
  decided_at: string | null;
}

const INBOX = ['submitted', 'under_review'];
const OUTBOX = ['approved', 'rejected', 'returned', 'fulfilled'];
const MGMT = ['admin', 'secretary', 'general_supervisor'];

/** الاحتياجات: للإدارة صندوقا «الوارد» (طلبات المراكز الجديدة) و«الصادر» (ما تم البت فيه وعاد للمراكز)، ولمستخدمي المراكز «طلباتي» مع الموافقات. */
export default async function NeedsPage({ searchParams }: { searchParams: Promise<{ box?: string }> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  if (!me.global_roles.length && !me.memberships.length) notFound();
  const mgmt = me.global_roles.some((r) => MGMT.includes(r));
  const box = sp.box === 'outbox' ? 'outbox' : 'inbox';

  let q = supabase.from('requests').select('*').order('created_at', { ascending: false }).limit(200);
  if (mgmt) q = q.in('status', box === 'inbox' ? INBOX : OUTBOX);
  const [{ data: rows, error }, { data: centers }, inCount, outCount] = await Promise.all([
    q,
    supabase.from('centers').select('id, name').eq('active', true).order('name'),
    mgmt ? supabase.from('requests').select('id', { count: 'exact', head: true }).in('status', INBOX) : Promise.resolve({ count: 0 }),
    mgmt ? supabase.from('requests').select('id', { count: 'exact', head: true }).in('status', OUTBOX) : Promise.resolve({ count: 0 }),
  ]);
  if (error) throw new Error(error.message);
  const list = (rows ?? []) as Req[];
  const centerName = new Map((centers ?? []).map((c) => [c.id as string, c.name as string]));
  const ids = [...new Set(list.map((r) => r.requester_id))];
  const { data: people } = ids.length ? await supabase.from('profiles').select('id, full_name').in('id', ids) : { data: [] as { id: string; full_name: string }[] };
  const nameOf = new Map((people ?? []).map((p) => [p.id as string, p.full_name as string]));
  const myCenters = (centers ?? []).filter((c) => me.memberships.some((m) => m.center_id === c.id));

  return (
    <>
      <PageHeader title="الاحتياجات" subtitle={mgmt ? 'طلبيات المراكز: الوارد للمراجعة والتعديل، والصادر بعد القرار' : 'أنشئ طلبية لاحتياج مركزك وتابع موافقة الإدارة عليها'} />
      {!mgmt && myCenters.length ? (
        <div className="mb-5">
          <RequestForm centers={myCenters} />
        </div>
      ) : null}

      {mgmt ? (
        <nav className="mb-5 flex gap-1 rounded-xl bg-navy-50 p-1 text-sm font-bold" aria-label="الوارد والصادر">
          <Link href="/correspondence/needs" className={`rounded-lg px-5 py-2 ${box === 'inbox' ? 'bg-white text-primary-container shadow-card' : 'text-ink-muted'}`}>
            الوارد <span className="ms-1 tabular-nums opacity-70">({inCount.count ?? 0})</span>
          </Link>
          <Link href="/correspondence/needs?box=outbox" className={`rounded-lg px-5 py-2 ${box === 'outbox' ? 'bg-white text-primary-container shadow-card' : 'text-ink-muted'}`}>
            الصادر <span className="ms-1 tabular-nums opacity-70">({outCount.count ?? 0})</span>
          </Link>
        </nav>
      ) : null}

      <Card title={mgmt ? (box === 'inbox' ? 'الطلبيات الواردة من المراكز' : 'الطلبيات الصادرة (تم البت فيها)') : 'طلباتي'}>
        {list.length ? (
          <Table head={['الرقم', 'العنوان', 'المركز', 'مقدِّم الطلب', 'الأولوية', mgmt && box === 'outbox' ? 'المعتمد' : 'التقديري', 'التاريخ', 'الحالة']}>
            {list.map((r) => {
              const st = REQUEST_STATUS[r.status] ?? { label: r.status, tone: 'gray' as const };
              const total = mgmt && box === 'outbox' ? r.approved_total : r.estimated_total;
              return (
                <tr key={r.id}>
                  <td className={`${td} tabular-nums text-xs text-ink-muted`}>{r.number}</td>
                  <td className={td}>
                    <Link href={`/correspondence/needs/${r.id}`} className="font-bold text-primary-container hover:underline">
                      {r.title}
                    </Link>
                  </td>
                  <td className={td}>{centerName.get(r.center_id) ?? '—'}</td>
                  <td className={td}>{nameOf.get(r.requester_id) ?? '—'}</td>
                  <td className={td}>{r.priority === 'urgent' ? <Badge tone="red">عاجلة</Badge> : <span className="text-xs text-ink-muted">عادية</span>}</td>
                  <td className={`${td} tabular-nums`}>{total === null ? '—' : total.toLocaleString('ar-EG')}</td>
                  <td className={`${td} text-xs tabular-nums`}>{new Date(r.created_at).toLocaleDateString('ar-EG')}</td>
                  <td className={td}>
                    <Badge tone={st.tone}>{st.label}</Badge>
                  </td>
                </tr>
              );
            })}
          </Table>
        ) : (
          <Empty>{mgmt ? (box === 'inbox' ? 'لا طلبيات واردة الآن.' : 'لا طلبيات صادرة بعد.') : 'لا طلبيات بعد. أنشئ أول طلبية لمركزك.'}</Empty>
        )}
      </Card>
    </>
  );
}
