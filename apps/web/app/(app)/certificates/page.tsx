import Link from 'next/link';
import type { ReactNode } from 'react';
import { Badge, Empty } from '@/components/ui';
import { Kpi, Section, TabBar } from '@/components/PageKit';
import { cell, DataTable, ListHeader, primaryLink } from '@/components/ListKit';
import { requireSession } from '@/lib/server/session';
import { CERT_KIND as KIND_AR, CERT_STATUS } from '@/lib/labels';
import { can } from '@/lib/me';
import { ApprovalBox, CenterApprovalBox, RequestCertificate, RerequestBox, type CenterPending, type Pending, type Rerequestable, type Signer } from './CertForms';

interface Row { id: string; serial: string; status: string; kind: string; title: string; student: string; center: string; created_at: string; issued_at: string | null; related: string | null }
const SORTS = { date: 'التاريخ', student: 'الطالب', title: 'الشهادة', center: 'المركز', status: 'الحالة' } as const;
type Sort = keyof typeof SORTS;

/** الشهادات (إعادة هيكلة بطلب المالك، spec/32: مؤشرات تصفّي، وتبويبات الموافقة والسجل والطلب). المرحلة 8: الطلب من المؤهَّلين، والسجل بالفرز */
export default async function CertificatesPage({ searchParams }: { searchParams: Promise<{ sort?: string; dir?: string; tab?: string; status?: string; level?: string; center?: string }> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  const [{ data: list }, { data: tpls }, { data: studs }] = await Promise.all([
    supabase.rpc('list_certificates', { p_limit: 500 }),
    supabase.rpc('active_certificate_templates'),
    supabase.from('students').select('id, profiles!students_profile_id_fkey(full_name)').limit(5000),
  ]);
  const rows = (list ?? []) as Row[];
  const sort: Sort = sp.sort && sp.sort in SORTS ? (sp.sort as Sort) : 'date';
  const dir = sp.dir === 'asc' ? 'asc' : sp.dir === 'desc' ? 'desc' : sort === 'date' ? 'desc' : 'asc';
  const key = (r: Row) => (sort === 'date' ? r.created_at : sort === 'status' ? r.status : r[sort]);
  rows.sort((a, b) => (dir === 'asc' ? 1 : -1) * String(key(a)).localeCompare(String(key(b)), 'ar'));
  const students = ((studs ?? []) as unknown as { id: string; profiles: { full_name: string } | null }[])
    .map((s) => ({ id: s.id, name: s.profiles?.full_name ?? '' }))
    .sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  const canApprove = can(me, 'certificates.approve');
  let approval: { pending: Pending[]; signatories: Signer[] } | null = null;
  if (canApprove) {
    const { data, error } = await supabase.rpc('certificate_approval_data');
    if (error) throw new Error(error.message);
    approval = data as { pending: Pending[]; signatories: Signer[] };
  }
  const manage = me.global_roles.some((r) => r === 'admin' || r === 'academy_director' || r === 'general_supervisor' || r === 'secretary');
  const canRequest = !!(tpls as unknown[] | null)?.length;
  const by = (s: string) => rows.filter((r) => r.status === s).length;
  const monthKey = new Date().toISOString().slice(0, 7);
  const issuedThisMonth = rows.filter((r) => r.status === 'issued' && (r.issued_at ?? r.created_at).startsWith(monthKey)).length;

  // المستوى الأول (اختبار البرنامج): مشرف المركز؛ الخادم يفرض النطاق ويصفّي القائمة بما يقرؤه
  const isCenterSup = me.memberships.some((m) => m.role === 'center_supervisor');
  // صندوق المشرف من RPC مخصص يصفّي بالحالة والمركز قبل أي حد (لا من list_certificates المقصوص عالمياً)
  let centerPending: CenterPending[] = [];
  // spec/126: مشرف التحفيظ يخلف مشرف المركز الغائب
  if (isCenterSup || me.global_roles.includes('hifz_supervisor')) {
    const { data, error } = await supabase.rpc('center_pending_certificates');
    if (error) throw new Error(error.message);
    centerPending = (data ?? []) as CenterPending[];
  }
  // ما رفضته الإدارة ويعاد طلبه: لمشرف المركز ومن يوافق
  let rerequest: Rerequestable[] = [];
  if (isCenterSup || canApprove) {
    const { data } = await supabase.rpc('rerequestable_certificates');
    rerequest = (data ?? []) as Rerequestable[];
  }
  const TABS = [
    ...(isCenterSup || centerPending.length ? [['center', `بانتظار اعتماد المركز (${centerPending.length})`]] : []),
    ...(approval ? [['pending', `بانتظار الموافقة (${approval.pending.length})`]] : []),
    ...(rerequest.length ? [['rejected', `رفضتها الإدارة (${rerequest.length})`]] : []),
    ['log', `السجل (${rows.length})`],
    ...(canRequest ? [['request', 'طلب شهادة']] : []),
  ] as [string, string][];
  const want = sp.level === 'center' ? 'center' : sp.tab;
  const tab = TABS.some(([k]) => k === want) ? (want as string) : centerPending.length ? 'center' : approval?.pending.length ? 'pending' : 'log';
  const show = sp.status ?? '';
  const shown = show ? rows.filter((r) => r.status === show) : rows;
  const head = (s: Sort) => (
    <Link href={`/certificates?tab=log${show ? `&status=${show}` : ''}&sort=${s}&dir=${sort === s && dir === 'asc' ? 'desc' : 'asc'}`} className="hover:underline">
      {SORTS[s]} {sort === s ? (dir === 'asc' ? '▲' : '▼') : ''}
    </Link>
  );
  const kpi = (status: string, node: ReactNode) => (
    <Link href={status === 'pending' ? '/certificates?tab=pending' : `/certificates?tab=log&status=${status}`} className={`block h-full rounded-2xl ${(tab === 'pending' && status === 'pending') || (tab === 'log' && show === status) ? 'ring-2 ring-gold' : ''}`}>
      {node}
    </Link>
  );

  return (
    <div className="space-y-6">
      <ListHeader
        title="الشهادات"
        subtitle="يطلبها مشرف المركز للناجحين، وتصدر بموافقة الإدارة بختم يُتحقق منه برمز QR"
        action={manage ? <Link href="/certificates/settings" className={primaryLink}>القوالب والموقّعون</Link> : null}
      />

      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        {kpi('pending', <Kpi label="بانتظار الموافقة" value={approval?.pending.length ?? by('pending_signatures')} hint="طلبات من المراكز تنتظر الإدارة" icon="alert" accent="gold" />)}
        {kpi('issued', <Kpi label="صادرة" value={by('issued')} hint={`${issuedThisMonth} هذا الشهر`} icon="star" accent="green" />)}
        {kpi('revoked', <Kpi label="ملغاة" value={by('revoked')} hint="تظهر «ملغاة» في صفحة التحقق" icon="shield" accent="info" />)}
        {kpi('rejected', <Kpi label="مرفوضة" value={by('rejected')} icon="clipboard" accent="navy" />)}
      </div>

      <TabBar base="/certificates" tabs={TABS} current={tab} label="أقسام الشهادات" />

      {tab === 'center' && isCenterSup ? (
        <Section title="بانتظار اعتماد المركز" subtitle="كشف الناجحين في اختبار البرنامج؛ عاين الشهادة، واعتمده كاملاً أو ارفض طالباً بسبب فيعود إلى برنامجه ليعيد الاختبار">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <CenterApprovalBox pending={centerPending} />
          </div>
        </Section>
      ) : null}

      {tab === 'rejected' && rerequest.length ? (
        <Section title={`رفضتها الإدارة (${rerequest.length})`} subtitle="تبقى نتيجة الطالب وإنهاء برنامجه؛ أعد طلب الشهادة (بعد تصحيح القالب مثلاً) فتذهب إلى الإدارة مباشرة">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <RerequestBox items={rerequest} />
          </div>
        </Section>
      ) : null}

      {tab === 'pending' && approval ? (
        <Section title="بانتظار الموافقة" subtitle="اختر التوقيعات وعاين الشهادة قبل الإصدار؛ فردياً أو جماعياً">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <ApprovalBox key={sp.center ?? ''} initialCenter={approval.pending.find((p) => p.center_id === sp.center)?.center} pending={approval.pending} signatories={approval.signatories} templates={(tpls ?? []) as { id: string; name: string; kind: string; title: string; body?: string }[]} />
          </div>
        </Section>
      ) : null}

      {tab === 'request' && canRequest ? (
        <Section title="طلب شهادة" subtitle="للطلاب المؤهَّلين باختبار معتمد ناجح، أو تكريم وإجازة بتبرير">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <RequestCertificate templates={(tpls ?? []) as { id: string; name: string; kind: string; title: string; body?: string }[]} students={students} />
          </div>
        </Section>
      ) : null}

      {tab === 'log' ? (
        <Section
          title={show ? `السجل: ${CERT_STATUS[show]?.label ?? show}` : 'سجل الشهادات'}
          subtitle="اضغط رأس العمود للفرز، والرقم لفتح الشهادة"
          action={show ? <Link href="/certificates?tab=log" className="text-sm font-bold text-gold-700 hover:underline">عرض الكل</Link> : undefined}
        >
          {shown.length ? (
            <DataTable head={['الرقم', head('student'), head('title'), head('center'), head('date'), head('status')]} minWidth="52rem">
              {shown.map((r) => {
                const st = CERT_STATUS[r.status] ?? { label: r.status, tone: 'gray' as const };
                return (
                  <tr key={r.id} className="hover:bg-paper">
                    <td className={cell}>
                      <Link href={`/certificates/${r.id}`} className="font-bold text-navy hover:underline"><span dir="ltr" className="text-xs tabular-nums">{r.serial}</span></Link>
                    </td>
                    <td className={`${cell} font-bold`}>{r.student}</td>
                    <td className={cell}>
                      {r.title} <span className="text-xs text-ink-muted">({KIND_AR[r.kind]}{r.related ? ` · ${r.related}` : ''})</span>
                    </td>
                    <td className={cell}>{r.center}</td>
                    <td className={`${cell} text-xs tabular-nums`}>{new Date(r.created_at).toLocaleDateString('ar-EG')}</td>
                    <td className={cell}><Badge tone={st.tone}>{st.label}</Badge></td>
                  </tr>
                );
              })}
            </DataTable>
          ) : (
            <Empty>لا شهادات في هذا العرض.</Empty>
          )}
        </Section>
      ) : null}
    </div>
  );
}
