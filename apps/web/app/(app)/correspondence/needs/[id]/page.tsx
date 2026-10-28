import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, Card, Notice, PageHeader } from '@/components/ui';
import { REQUEST_STATUS } from '@/lib/labels';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { FulfillButton, RequestForm, ReviewPanel, type ReviewItem } from '../NeedsForms';

const MGMT = ['admin', 'secretary', 'general_supervisor'];
const ACTION_AR: Record<string, string> = { submitted: 'قُدِّمت الطلبية', edited: 'عدّلت الإدارة البنود المعتمدة', returned: 'أُعيدت للتعديل', resubmitted: 'أُعيد تقديمها بعد التعديل', approved: 'وافقت الإدارة', rejected: 'رُفضت', fulfilled: 'تم التنفيذ' };
const money = (n: number | null) => (n === null ? '—' : n.toLocaleString('ar-EG', { maximumFractionDigits: 2 }));

export default async function RequestPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();
  const mgmt = me.global_roles.some((r) => MGMT.includes(r));

  const { data: req } = await supabase.from('requests').select('*').eq('id', id).maybeSingle();
  if (!req) notFound();
  const [{ data: items }, { data: events }, { data: center }] = await Promise.all([
    supabase.from('request_items').select('*').eq('request_id', id).order('position'),
    supabase.from('request_events').select('*').eq('request_id', id).order('created_at'),
    supabase.from('centers').select('name').eq('id', req.center_id).maybeSingle(),
  ]);
  const personIds = [...new Set([req.requester_id as string, ...(events ?? []).map((e) => e.actor_id as string).filter(Boolean)])];
  const { data: people } = await supabase.from('profiles').select('id, full_name').in('id', personIds);
  const nameOf = new Map((people ?? []).map((p) => [p.id as string, p.full_name as string]));
  const list = (items ?? []) as ReviewItem[];
  const st = REQUEST_STATUS[req.status] ?? { label: req.status, tone: 'gray' as const };
  const inInbox = req.status === 'submitted' || req.status === 'under_review';
  const mine = req.requester_id === me.profile.id || me.memberships.some((m) => m.role === 'center_supervisor' && m.center_id === req.center_id);
  const decided = !inInbox && req.status !== 'returned';

  return (
    <>
      <PageHeader
        title={req.title}
        subtitle={`${req.number} · ${center?.name ?? ''}`}
        actions={
          <Link href={mgmt ? (inInbox ? '/correspondence/needs' : '/correspondence/needs?box=outbox') : '/correspondence/needs'} className="text-sm font-bold text-primary-container hover:underline">
            رجوع إلى القائمة
          </Link>
        }
      />
      <div className="space-y-5">
        <Card>
          <div className="flex flex-wrap items-center gap-2">
            <Badge tone={st.tone}>{st.label}</Badge>
            {req.priority === 'urgent' ? <Badge tone="red">عاجلة</Badge> : null}
          </div>
          <dl className="mt-4 grid gap-x-8 gap-y-2 text-sm sm:grid-cols-2 lg:grid-cols-4">
            <div><dt className="text-ink-muted">مقدِّم الطلب</dt><dd className="font-bold">{nameOf.get(req.requester_id) ?? '—'}</dd></div>
            <div><dt className="text-ink-muted">تاريخ التقديم</dt><dd className="font-bold tabular-nums">{new Date(req.created_at).toLocaleDateString('ar-EG')}</dd></div>
            <div><dt className="text-ink-muted">مطلوبة قبل</dt><dd className="font-bold tabular-nums">{req.needed_by ? new Date(`${req.needed_by}T00:00:00Z`).toLocaleDateString('ar-EG', { timeZone: 'UTC' }) : '—'}</dd></div>
            <div><dt className="text-ink-muted">{decided && req.approved_total !== null ? 'المعتمد (تقديري)' : 'التقديري'}</dt><dd className="font-bold tabular-nums">{money(decided && req.approved_total !== null ? req.approved_total : req.estimated_total)}</dd></div>
          </dl>
          {req.justification ? <p className="mt-4 rounded-xl bg-navy-50/60 p-3 text-sm leading-7">{req.justification}</p> : null}
          {req.decision_note ? (
            <div className="mt-4">
              <Notice kind={req.status === 'rejected' ? 'error' : req.status === 'returned' ? 'info' : 'success'}>
                <b>قرار الإدارة:</b> {req.decision_note}
              </Notice>
            </div>
          ) : null}
        </Card>

        {mgmt && inInbox ? (
          <Card title="مراجعة الطلبية واتخاذ القرار">
            <ReviewPanel requestId={id} items={list} />
          </Card>
        ) : (
          <Card title="البنود">
            <div className="overflow-x-auto rounded-xl border border-line">
              <table className="w-full min-w-[36rem] border-collapse text-sm">
                <thead className="bg-navy-50 text-primary-container">
                  <tr>
                    {['البند', 'طلب المركز', decided ? 'المعتمد' : '—', 'ملاحظة'].map((h) => (
                      <th key={h} className="px-3 py-2.5 text-right text-xs font-bold">{h}</th>
                    ))}
                  </tr>
                </thead>
                <tbody className="divide-y divide-line-soft">
                  {list.map((it) => {
                    const dropped = decided && it.approved_quantity === 0;
                    return (
                      <tr key={it.id} className={dropped ? 'opacity-60' : ''}>
                        <td className="px-3 py-2.5 font-bold">{it.name}</td>
                        <td className="px-3 py-2.5 text-xs tabular-nums text-ink-muted">{it.quantity} {it.unit ?? ''}{it.unit_price !== null ? ` × ${it.unit_price}` : ''}</td>
                        <td className="px-3 py-2.5 text-xs tabular-nums">
                          {decided ? (dropped ? <Badge tone="red">محذوف</Badge> : <b className={it.approved_quantity !== it.quantity ? 'text-warn-fg' : 'text-ok-fg'}>{it.approved_quantity ?? it.quantity} {it.unit ?? ''}{(it.approved_unit_price ?? it.unit_price) !== null ? ` × ${it.approved_unit_price ?? it.unit_price}` : ''}</b>) : '—'}
                        </td>
                        <td className="px-3 py-2.5 text-xs text-ink-muted">{[it.note, it.approved_note && `الإدارة: ${it.approved_note}`].filter(Boolean).join(' · ') || '—'}</td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          </Card>
        )}

        {mgmt && req.status === 'approved' ? (
          <Card title="التنفيذ">
            <FulfillButton requestId={id} />
          </Card>
        ) : null}

        {req.status === 'returned' && mine ? (
          <RequestForm
            centers={[]}
            initial={{ id, title: req.title, justification: req.justification, needed_by: req.needed_by, items: list.map((i) => ({ name: i.name, quantity: i.quantity, unit: i.unit, unit_price: i.unit_price, note: i.note })) }}
          />
        ) : null}

        <Card title="المسار">
          <ol className="space-y-3 text-sm">
            {(events ?? []).map((e) => (
              <li key={e.id} className="flex flex-wrap items-baseline gap-x-3 gap-y-0.5 border-s-2 border-gold ps-3">
                <b className="text-primary-container">{ACTION_AR[e.action] ?? e.action}</b>
                <span className="text-xs text-ink-muted">{nameOf.get(e.actor_id as string) ?? ''} · {new Date(e.created_at).toLocaleString('ar-EG', { dateStyle: 'medium', timeStyle: 'short' })}</span>
                {e.note ? <span className="basis-full text-ink-muted">{e.note}</span> : null}
              </li>
            ))}
          </ol>
        </Card>
      </div>
    </>
  );
}
