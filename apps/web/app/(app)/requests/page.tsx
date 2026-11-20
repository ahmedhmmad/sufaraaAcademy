import { PdfDownload } from '@/components/PdfDownload';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, Empty } from '@/components/ui';
import { Kpi, Section } from '@/components/PageKit';
import { cell, ListHeader } from '@/components/ListKit';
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
}
interface Pending { entity_id: string }
interface Progress { current_step: number; steps: number; step_name: string; escalated: boolean }

// D86: صناديق لكل من يرى الطلبيات (القراءة مقيَّدة في قاعدة البيانات: الإدارة الكل، ومشرف المركز مركزه، والمقدِّم طلباته)
const BOXES = {
  inbox: { label: 'بانتظار اعتمادي', statuses: null },
  active: { label: 'قيد الاعتماد والمُعادة', statuses: ['draft', 'in_review', 'returned'] },
  approved: { label: 'المعتمدة', statuses: ['approved', 'in_execution'] },
  archive: { label: 'الأرشيف', statuses: ['done', 'closed', 'rejected', 'cancelled'] },
} as const;
type Box = keyof typeof BOXES;

const SORTS = {
  date: { label: 'التاريخ' },
  title: { label: 'العنوان' },
  center: { label: 'المركز' },
  requester: { label: 'مقدِّم الطلب' },
  priority: { label: 'الأولوية' },
} as const;
type Sort = keyof typeof SORTS;

/** الطلبيات: «بانتظار اعتمادي»، وقيد الاعتماد، والمعتمدة، والأرشيف؛ بفرز حسب التاريخ والعنوان والمركز والمقدِّم والأولوية. */
export default async function RequestsPage({ searchParams }: { searchParams: Promise<{ box?: string; sort?: string; dir?: string }> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  if (!me.global_roles.length && !me.memberships.length) notFound();
  const { data: pendingData } = await supabase.rpc('my_pending_approvals', { p_entity_type: 'request' });
  const pending = (pendingData ?? []) as Pending[];
  const box: Box = sp.box && sp.box in BOXES ? (sp.box as Box) : pending.length ? 'inbox' : 'active';
  const sort: Sort = sp.sort && sp.sort in SORTS ? (sp.sort as Sort) : 'date';
  const dir = sp.dir === 'asc' ? 'asc' : sp.dir === 'desc' ? 'desc' : sort === 'date' ? 'desc' : 'asc';

  let q = supabase.from('requests').select('*').order('created_at', { ascending: false }).limit(300);
  if (box === 'inbox') q = q.in('id', pending.length ? pending.map((p) => p.entity_id) : ['00000000-0000-0000-0000-000000000000']);
  else q = q.in('status', [...BOXES[box].statuses!]);
  // المسودة لصاحبها وحده
  q = q.or(`status.neq.draft,requester_id.eq.${me.profile.id}`);
  const [{ data: rows, error }, { data: centers }, { data: types }] = await Promise.all([
    q,
    supabase.from('centers').select('id, name').order('name'),
    supabase.from('request_types').select('id, name').eq('active', true).order('name'),
  ]);
  if (error) throw new Error(error.message);
  const list = (rows ?? []) as Req[];
  const ids = [...new Set(list.map((r) => r.requester_id))];
  const inReview = list.filter((r) => r.status === 'in_review').map((r) => r.id);
  const [{ data: people }, { data: progressData }] = await Promise.all([
    ids.length ? supabase.from('profiles').select('id, full_name').in('id', ids) : Promise.resolve({ data: [] as { id: string; full_name: string }[] }),
    inReview.length ? supabase.rpc('request_progress', { p_ids: inReview }) : Promise.resolve({ data: {} }),
  ]);
  const progress = (progressData ?? {}) as Record<string, Progress>;
  const centerName = new Map((centers ?? []).map((c) => [c.id as string, c.name as string]));
  const nameOf = new Map((people ?? []).map((p) => [p.id as string, p.full_name as string]));
  const myCenters = (centers ?? []).filter((c) => me.memberships.some((m) => m.center_id === c.id));

  const key = (r: Req): string | number =>
    sort === 'title' ? r.title : sort === 'center' ? centerName.get(r.center_id) ?? '' : sort === 'requester' ? nameOf.get(r.requester_id) ?? '' : sort === 'priority' ? (r.priority === 'urgent' ? 0 : 1) : r.created_at;
  const sorted = [...list].sort((a, b) => {
    const x = key(a);
    const y = key(b);
    const c = typeof x === 'number' && typeof y === 'number' ? x - y : String(x).localeCompare(String(y), 'ar');
    return (dir === 'asc' ? c : -c) || b.created_at.localeCompare(a.created_at);
  });
  const href = (p: { box?: Box; sort?: Sort; dir?: string }) => {
    const u = new URLSearchParams({ box: p.box ?? box, sort: p.sort ?? sort, dir: p.dir ?? dir });
    return `/requests?${u.toString()}`;
  };
  const head = (s: Sort | null, label: string) =>
    s ? (
      <Link href={href({ sort: s, dir: sort === s && dir === 'asc' ? 'desc' : 'asc' })} className="inline-flex items-center gap-1 hover:underline" aria-label={`فرز حسب ${label}`}>
        {label}
        {sort === s ? <span aria-hidden="true">{dir === 'asc' ? '▲' : '▼'}</span> : null}
      </Link>
    ) : (
      label
    );
  const showApproved = box === 'approved' || box === 'archive';
  // عدد كل صندوق (القراءة مقيَّدة بالقاعدة كما في القائمة)
  const { data: allStatuses } = await supabase.from('requests').select('status').or(`status.neq.draft,requester_id.eq.${me.profile.id}`).limit(5000);
  const countBox = (k: Box) => (k === 'inbox' ? pending.length : (allStatuses ?? []).filter((r) => (BOXES[k].statuses as readonly string[]).includes(r.status as string)).length);
  const urgent = (allStatuses ?? []).length ? list.filter((r) => r.priority === 'urgent').length : 0;
  const BOX_KPI: Record<Box, { icon: 'alert' | 'clock' | 'check' | 'clipboard'; accent: 'gold' | 'navy' | 'green' | 'info'; hint: string }> = {
    inbox: { icon: 'alert', accent: 'gold', hint: 'تنتظر قرارك الآن' },
    active: { icon: 'clock', accent: 'navy', hint: 'في مسار الاعتماد أو أُعيدت للتعديل' },
    approved: { icon: 'check', accent: 'green', hint: 'معتمدة أو قيد التنفيذ' },
    archive: { icon: 'clipboard', accent: 'info', hint: 'منفَّذة أو مرفوضة أو ملغاة' },
  };

  return (
    <div className="space-y-6">
      <ListHeader title="الطلبيات" subtitle="احتياجات المراكز: يقدّمها المركز، ويعتمدها مشرفه ثم الإدارة، ثم تُنفَّذ" />

      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        {(Object.keys(BOXES) as Box[]).map((k) => (
          <Link key={k} href={href({ box: k })} className={`block h-full rounded-2xl ${box === k ? 'ring-2 ring-gold' : ''}`}>
            <Kpi label={BOXES[k].label} value={countBox(k)} hint={BOX_KPI[k].hint} icon={BOX_KPI[k].icon} accent={BOX_KPI[k].accent} />
          </Link>
        ))}
      </div>

      {myCenters.length ? <RequestForm centers={myCenters} types={(types ?? []) as { id: string; name: string }[]} /> : null}

      <Section title={BOXES[box].label} subtitle={urgent ? `${urgent} عاجلة في هذا الصندوق` : 'اضغط رأس العمود للفرز'}>
        {sorted.length ? (
          <div className="overflow-x-auto rounded-2xl border border-line bg-white shadow-card">
            <table className="w-full min-w-[60rem] text-sm">
              <thead className="bg-navy-50 text-navy">
                <tr>
                  {[
                    'الرقم',
                    head('title', 'العنوان'),
                    head('center', 'المركز'),
                    head('requester', 'مقدِّم الطلب'),
                    head('priority', 'الأولوية'),
                    showApproved ? 'المعتمد' : 'التقديري',
                    head('date', 'التاريخ'),
                    'الحالة',
                    '',
                  ].map((h, i) => (
                    <th key={i} className="whitespace-nowrap px-4 py-3 text-start text-xs font-extrabold">{h}</th>
                  ))}
                </tr>
              </thead>
              <tbody className="divide-y divide-line">
                {sorted.map((r) => {
                  const st = REQUEST_STATUS[r.status] ?? { label: r.status, tone: 'gray' as const };
                  const total = showApproved ? (r.approved_total ?? r.estimated_total) : r.estimated_total;
                  const p = progress[r.id];
                  return (
                    <tr key={r.id} className="hover:bg-paper">
                      <td className={`${cell} tabular-nums text-xs text-ink-muted`}>{r.number}</td>
                      <td className={cell}>
                        <Link href={`/requests/${r.id}`} className="font-bold text-navy hover:underline">{r.title}</Link>
                      </td>
                      <td className={cell}>{centerName.get(r.center_id) ?? '—'}</td>
                      <td className={cell}>{nameOf.get(r.requester_id) ?? '—'}</td>
                      <td className={cell}>{r.priority === 'urgent' ? <Badge tone="red">عاجلة</Badge> : <span className="text-xs text-ink-muted">عادية</span>}</td>
                      <td className={`${cell} tabular-nums`}>{total === null ? '—' : total.toLocaleString('ar-EG')}</td>
                      <td className={`${cell} text-xs tabular-nums`}>{new Date(r.created_at).toLocaleDateString('ar-EG')}</td>
                      <td className={cell}>
                        <Badge tone={st.tone}>{st.label}</Badge>
                        {p ? (
                          <div className="mt-1 text-xs text-ink-muted">
                            الخطوة {p.current_step} من {p.steps}: {p.step_name}
                            {p.escalated ? ' · مُصعَّدة' : ''}
                          </div>
                        ) : null}
                      </td>
                      <td className={cell}>
                        {box === 'inbox' ? (
                          <Link href={`/requests/${r.id}`} className="text-xs font-bold text-gold-700 hover:underline">مراجعة واعتماد</Link>
                        ) : (
                          <span className="inline-flex items-start gap-2"><Link href={`/request-print/${r.id}`} target="_blank" className="text-xs font-bold text-gold-700 hover:underline">PDF</Link><PdfDownload path={`/request-print/${r.id}`} label="تنزيل" className="text-xs font-bold text-navy hover:underline disabled:opacity-60" /></span>
                        )}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        ) : (
          <Empty>{box === 'inbox' ? 'لا طلبيات بانتظار اعتمادك.' : 'لا طلبيات في هذا الصندوق.'}</Empty>
        )}
      </Section>
    </div>
  );
}
