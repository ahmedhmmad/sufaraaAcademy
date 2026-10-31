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

const OUTBOX = ['approved', 'returned', 'in_execution'];
// 7ح: أرشيف الطلبيات المنتهية (تمت أو أُغلقت أو رُفضت أو أُلغيت)، للقراءة لكل من يرى الطلبية
const ARCHIVE = ['done', 'closed', 'rejected', 'cancelled'];
const MGMT = ['admin', 'secretary', 'general_supervisor'];

interface Pending { entity_id: string; step_name: string; current_step: number; steps: number; escalated: boolean }

/** الاحتياجات: صندوق «بانتظار اعتمادي» لكل معتمِد في خطوته (مشرف المركز ثم الإدارة، D83)، و«الصادر» للإدارة، و«طلباتي» لمستخدمي المراكز. */
export default async function NeedsPage({ searchParams }: { searchParams: Promise<{ box?: string }> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  if (!me.global_roles.length && !me.memberships.length) notFound();
  const mgmt = me.global_roles.some((r) => MGMT.includes(r));
  const { data: pendingData } = await supabase.rpc('my_pending_approvals', { p_entity_type: 'request' });
  const pending = (pendingData ?? []) as Pending[];
  const pendingOf = new Map(pending.map((p) => [p.entity_id, p]));
  const box =
    sp.box === 'archive' ? 'archive' : sp.box === 'outbox' && mgmt ? 'outbox' : sp.box === 'mine' || (!pending.length && !mgmt) ? 'mine' : 'inbox';

  let q = supabase.from('requests').select('*').order('created_at', { ascending: false }).limit(200);
  if (box === 'inbox') q = q.in('id', pending.length ? pending.map((p) => p.entity_id) : ['00000000-0000-0000-0000-000000000000']);
  else if (box === 'outbox') q = q.in('status', OUTBOX);
  else if (box === 'archive') q = q.in('status', ARCHIVE);
  else q = q.or(`requester_id.eq.${me.profile.id},status.in.(draft,in_review,returned)`);
  const [{ data: rows, error }, { data: centers }, outCount, { data: types }] = await Promise.all([
    q,
    supabase.from('centers').select('id, name').eq('active', true).order('name'),
    mgmt ? supabase.from('requests').select('id', { count: 'exact', head: true }).in('status', OUTBOX) : Promise.resolve({ count: 0 }),
    supabase.from('request_types').select('id, name').eq('active', true).order('name'),
  ]);
  if (error) throw new Error(error.message);
  const list = (rows ?? []) as Req[];
  const tab = (key: string, label: string, count?: number) => (
    <Link key={key} href={`/correspondence/needs?box=${key}`} className={`rounded-lg px-5 py-2 ${box === key ? 'bg-white text-primary-container shadow-card' : 'text-ink-muted'}`}>
      {label} {count === undefined ? null : <span className="ms-1 tabular-nums opacity-70">({count})</span>}
    </Link>
  );
  const centerName = new Map((centers ?? []).map((c) => [c.id as string, c.name as string]));
  const ids = [...new Set(list.map((r) => r.requester_id))];
  const { data: people } = ids.length ? await supabase.from('profiles').select('id, full_name').in('id', ids) : { data: [] as { id: string; full_name: string }[] };
  const nameOf = new Map((people ?? []).map((p) => [p.id as string, p.full_name as string]));
  const myCenters = (centers ?? []).filter((c) => me.memberships.some((m) => m.center_id === c.id));

  return (
    <>
      <PageHeader title="الاحتياجات" subtitle="طلبيات المراكز: تُعتمد من مشرف المركز ثم الإدارة" />
      {myCenters.length ? (
        <div className="mb-5">
          <RequestForm centers={myCenters} types={(types ?? []) as { id: string; name: string }[]} />
        </div>
      ) : null}

      <nav className="mb-5 flex flex-wrap gap-1 rounded-xl bg-navy-50 p-1 text-sm font-bold" aria-label="صناديق الطلبيات">
        {pending.length || mgmt ? tab('inbox', 'بانتظار اعتمادي', pending.length) : null}
        {tab('mine', 'طلبات مركزي وطلباتي')}
        {mgmt ? tab('outbox', 'الصادر', outCount.count ?? 0) : null}
        {tab('archive', 'الأرشيف')}
      </nav>

      <Card title={box === 'inbox' ? 'بانتظار اعتمادي' : box === 'outbox' ? 'الصادر: معتمدة أو مُعادة أو قيد التنفيذ' : box === 'archive' ? 'أرشيف الطلبيات المنتهية' : 'طلبات مركزي وطلباتي'}>
        {list.length ? (
          <Table head={['الرقم', 'العنوان', 'المركز', 'مقدِّم الطلب', 'الأولوية', box === 'outbox' || box === 'archive' ? 'المعتمد' : 'التقديري', 'التاريخ', 'الحالة']}>
            {list.map((r) => {
              const st = REQUEST_STATUS[r.status] ?? { label: r.status, tone: 'gray' as const };
              const total = box === 'outbox' || box === 'archive' ? (r.approved_total ?? r.estimated_total) : r.estimated_total;
              const p = pendingOf.get(r.id);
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
                    {p ? <div className="mt-1 text-xs text-ink-muted">الخطوة {p.current_step}/{p.steps}: {p.step_name}{p.escalated ? ' · مُصعَّدة' : ''}</div> : null}
                  </td>
                </tr>
              );
            })}
          </Table>
        ) : (
          <Empty>{box === 'inbox' ? 'لا طلبيات بانتظار اعتمادك.' : box === 'outbox' ? 'لا طلبيات صادرة بعد.' : box === 'archive' ? 'لا طلبيات منتهية بعد.' : 'لا طلبيات بعد. أنشئ أول طلبية لمركزك.'}</Empty>
        )}
      </Card>
    </>
  );
}
