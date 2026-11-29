import { PdfDownload } from '@/components/PdfDownload';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, Card, Notice } from '@/components/ui';
import { EntityHero } from '@/components/PageKit';
import { REQUEST_STATUS } from '@/lib/labels';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { FINANCE_STATUS } from '@/lib/finance-workflows';
import { FinanceAttachment } from '../../finance/FinanceAttachment';
import { Attachments, FulfillButton, RequestForm, ReviewPanel, type Attachment, type ReviewItem } from '../NeedsForms';

// التنفيذ: الإدارة كما في D67، ومن يملك requests.execute (السكرتير والمحاسب)
const EXEC = ['admin', 'academy_director', 'secretary', 'general_supervisor', 'accountant'];
const ACTION_AR: Record<string, string> = {
  created: 'أُنشئت الطلبية', submitted: 'أُرسلت للاعتماد', edited: 'عُدِّلت', step_approved: 'اعتُمدت خطوة', returned: 'أُعيدت لصاحب الطلب للتعديل', returned_to_step: 'أُعيدت للخطوة السابقة بالتعديلات',
  resubmitted: 'أُعيد تقديمها بعد التعديل', approved: 'اعتُمدت نهائياً', rejected: 'رُفضت', execution_started: 'بدأ التنفيذ', payment_reversed: 'عُكس صرف الطلبية', fulfilled: 'تم التنفيذ', cancelled: 'أُلغيت',
};

interface WfStep { step_no: number; name: string; can_edit: boolean; escalated: boolean }
interface WfAction { step_no: number; cycle: number; action: string; escalated: boolean; comment: string | null; at: string; actor_name: string | null }
interface Workflow { status: string; current_step: number; cycle: number; steps: WfStep[]; actions: WfAction[]; my_mode: 'normal' | 'escalated' | null }
const money = (n: number | null) => (n === null ? '—' : n.toLocaleString('ar-EG', { maximumFractionDigits: 2 }));

export default async function RequestPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();
  const exec = me.global_roles.some((r) => EXEC.includes(r));

  const { data: req } = await supabase.from('requests').select('*').eq('id', id).maybeSingle();
  if (!req) notFound();
  const [{ data: items }, { data: events }, { data: center }, { data: wfData }, { data: files }, { data: types }, { data: voucherStatus }, { data: invoiceAttempt }] = await Promise.all([
    supabase.from('request_items').select('*').eq('request_id', id).order('position'),
    supabase.from('request_events').select('*').eq('request_id', id).order('created_at'),
    supabase.from('centers').select('name').eq('id', req.center_id).maybeSingle(),
    supabase.rpc('get_workflow', { p_entity_type: 'request', p_entity_id: id }),
    supabase.from('request_attachments').select('id, file_name, file_size').eq('request_id', id).order('created_at'),
    supabase.from('request_types').select('id, name, active').order('name'),
    supabase.rpc('finance_request_status', { p_request: id }),
    supabase.rpc('finance_invoice_attempt', { p_request: id }),
  ]);
  const typeName = (types ?? []).find((t) => t.id === req.type_id)?.name as string | undefined;
  const wf = (wfData ?? null) as Workflow | null;
  const purchase = Boolean(req.purchase_currency || voucherStatus);
  const curStep = wf?.status === 'in_progress' ? wf.steps.find((x) => x.step_no === wf.current_step) : undefined;
  const personIds = [...new Set([req.requester_id as string, ...(events ?? []).map((e) => e.actor_id as string).filter(Boolean)])];
  const { data: people } = await supabase.from('profiles').select('id, full_name').in('id', personIds);
  const nameOf = new Map((people ?? []).map((p) => [p.id as string, p.full_name as string]));
  const list = (items ?? []) as ReviewItem[];
  const st = REQUEST_STATUS[req.status] ?? { label: req.status, tone: 'gray' as const };
  const canAct = !!wf?.my_mode && !!curStep;
  const mine = req.requester_id === me.profile.id || me.memberships.some((m) => m.role === 'center_supervisor' && m.center_id === req.center_id);
  const editable = (req.status === 'draft' || req.status === 'returned') && mine;
  const decided = ['approved', 'in_execution', 'done', 'closed', 'rejected'].includes(req.status);
  // D89: تعديلات المعتمِدين على البنود ظاهرة لصاحب الطلب وغيره قبل القرار النهائي أيضاً
  const reviewed = decided || list.some((i) => i.approved_quantity !== null);

  return (
    <>
      <EntityHero
        back={{ href: '/requests', label: 'الطلبيات' }}
        title={req.title}
        meta={
          <>
            <span className="tabular-nums">{req.number}</span>
            {center?.name ? <Link href={`/centers/${req.center_id}`} className="hover:underline">{center.name}</Link> : null}
            <span>مقدِّم الطلب: {nameOf.get(req.requester_id) ?? '—'}</span>
          </>
        }
        badges={
          <>
            <Badge tone={st.tone}>{st.label}</Badge>
            {req.priority === 'urgent' ? <Badge tone="red">عاجلة</Badge> : null}
            {typeName ? <Badge tone="navy">{typeName}</Badge> : null}
          </>
        }
        actions={
          <div className="flex flex-wrap items-center gap-2">
            <PdfDownload path={`/request-print/${id}`} />
            <Link href={`/request-print/${id}?auto=1`} target="_blank" className="inline-flex h-11 items-center rounded-xl border border-gold/40 bg-gold-gradient px-4 text-sm font-bold text-navy-900">
              طباعة / PDF
            </Link>
          </div>
        }
      />
      <div className="mt-6 space-y-5">
        <Card>
          <dl className="grid gap-x-8 gap-y-3 text-sm sm:grid-cols-2 lg:grid-cols-4">
            <div><dt className="font-bold text-gold-700">تاريخ التقديم :</dt><dd className="font-bold tabular-nums text-navy">{new Date(req.created_at).toLocaleDateString('ar-EG')}</dd></div>
            <div><dt className="font-bold text-gold-700">مطلوبة قبل :</dt><dd className="font-bold tabular-nums text-navy">{req.needed_by ? new Date(`${req.needed_by}T00:00:00Z`).toLocaleDateString('ar-EG', { timeZone: 'UTC' }) : '—'}</dd></div>
            <div><dt className="font-bold text-gold-700">{decided && req.approved_total !== null ? 'المعتمد (تقديري) :' : 'التقديري :'}</dt><dd className="font-bold tabular-nums text-navy">{money(decided && req.approved_total !== null ? req.approved_total : req.estimated_total)} {req.purchase_currency}</dd></div>
            <div><dt className="font-bold text-gold-700">عدد البنود :</dt><dd className="font-bold tabular-nums text-navy">{list.length}</dd></div>
          </dl>
          {req.justification ? <p className="mt-4 rounded-xl bg-navy-50/60 p-3 text-sm leading-7">{req.justification}</p> : null}
          {req.decision_note ? (
            <div className="mt-4">
              <Notice kind={req.status === 'rejected' ? 'error' : req.status === 'returned' ? 'info' : 'success'}>
                <b>ملاحظة القرار:</b> {req.decision_note}
              </Notice>
            </div>
          ) : null}
        </Card>

        {wf ? (
          <Card title={`مسار الاعتماد${wf.cycle > 1 ? ` (الدورة ${wf.cycle})` : ''}`}>
            <ol className="grid gap-2 sm:grid-cols-[repeat(auto-fit,minmax(12rem,1fr))]">
              {wf.steps.map((x) => {
                const act = wf.actions.filter((a) => a.step_no === x.step_no && a.cycle === wf.cycle).at(-1);
                const current = wf.status === 'in_progress' && x.step_no === wf.current_step;
                return (
                  <li key={x.step_no} className={`rounded-xl border p-3 text-sm ${current ? 'border-gold bg-gold-soft' : 'border-line'}`}>
                    <div className="font-bold text-navy">{x.step_no}. {x.name}</div>
                    {act ? (
                      <div className="mt-1 text-xs text-ink-muted">
                        {act.action === 'approve' ? 'اعتمدها' : act.action === 'reject' ? 'رفضها' : 'أعادها'} {act.actor_name ?? ''}
                        {act.escalated ? ' (بالتصعيد)' : ''} · {new Date(act.at).toLocaleString('ar-EG', { dateStyle: 'medium', timeStyle: 'short' })}
                      </div>
                    ) : current ? (
                      <div className="mt-1 flex flex-wrap gap-1 text-xs text-ink-muted">بانتظار الاعتماد{x.escalated ? <Badge tone="gold">مُصعَّد للمشرف العام</Badge> : null}</div>
                    ) : (
                      <div className="mt-1 text-xs text-ink-muted">لم تبدأ</div>
                    )}
                  </li>
                );
              })}
            </ol>
          </Card>
        ) : null}

        {canAct ? (
          <Card title={`اعتماد الخطوة: ${curStep!.name}${wf!.my_mode === 'escalated' ? ' (مُصعَّدة إليك)' : ''}`}>
            <ReviewPanel requestId={id} items={list} canEdit={curStep!.can_edit} final={wf!.current_step === wf!.steps.length} hasPrev={wf!.current_step > 1} />
          </Card>
        ) : (
          <Card title="البنود">
            <div className="overflow-x-auto rounded-xl border border-line">
              <table className="w-full min-w-[36rem] border-collapse text-sm">
                <thead className="bg-navy-50 text-primary-container">
                  <tr>
                    {['البند', 'طلب المركز', reviewed ? (decided ? 'المعتمد' : 'بعد مراجعة المعتمِدين') : '—', 'ملاحظة'].map((h) => (
                      <th key={h} className="px-3 py-2.5 text-right text-xs font-bold">{h}</th>
                    ))}
                  </tr>
                </thead>
                <tbody className="divide-y divide-line-soft">
                  {list.map((it) => {
                    const dropped = reviewed && it.approved_quantity === 0;
                    return (
                      <tr key={it.id} className={dropped ? 'opacity-60' : ''}>
                        <td className="px-3 py-2.5 font-bold">{it.name}</td>
                        <td className="px-3 py-2.5 text-xs tabular-nums text-ink-muted">{it.quantity} {it.unit ?? ''}{it.unit_price !== null ? ` × ${it.unit_price}` : ''}</td>
                        <td className="px-3 py-2.5 text-xs tabular-nums">
                          {reviewed ? (dropped ? <Badge tone="red">محذوف</Badge> : <b className={it.approved_quantity !== it.quantity ? 'text-warn-fg' : 'text-ok-fg'}>{it.approved_quantity ?? it.quantity} {it.unit ?? ''}{(it.approved_unit_price ?? it.unit_price) !== null ? ` × ${it.approved_unit_price ?? it.unit_price}` : ''}</b>) : '—'}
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

        {((exec && (req.status === 'approved' || req.status === 'in_execution')) || voucherStatus) ? (
          <Card title="التنفيذ">
            <div className="space-y-3">
              {exec && (req.status === 'approved' || (req.status === 'in_execution' && !purchase)) ?
                <FulfillButton requestId={id} status={req.status} purchase={purchase} /> : null}
              {voucherStatus ? <Badge tone={voucherStatus === 'paid' ? 'green' : 'gold'}>{FINANCE_STATUS[voucherStatus]}</Badge> : null}
              {typeof invoiceAttempt === 'number' ? <FinanceAttachment endpoint={`/api/v1/requests/${id}/attachments`} label="فاتورة الشراء" invoiceAttempt={invoiceAttempt} /> : null}
            </div>
          </Card>
        ) : null}

        <Card title="المرفقات">
          <Attachments requestId={id} items={(files ?? []) as Attachment[]} canEdit={editable} />
        </Card>

        {editable ? (
          <RequestForm
            centers={[]}
            types={(types ?? []).filter((t) => t.active || t.id === req.type_id).map((t) => ({ id: t.id as string, name: t.name as string }))}
            initial={{ id, status: req.status, type_id: req.type_id, department: (req as { department?: string | null }).department ?? null, purchase_currency: req.purchase_currency, title: req.title, justification: req.justification, needed_by: req.needed_by, items: list
              // D89: يبدأ صاحب الطلب من المعتمد بعد التعديلات (البند المرفوض لا يظهر، وعدده وسعره المعدَّلان مكانهما)
              .filter((i) => i.approved_quantity !== 0)
              .map((i) => ({ name: i.name, quantity: i.approved_quantity ?? i.quantity, unit: i.unit, unit_price: i.approved_unit_price ?? i.unit_price, note: [i.note, i.approved_note].filter(Boolean).join(' · ') || null })) }}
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
