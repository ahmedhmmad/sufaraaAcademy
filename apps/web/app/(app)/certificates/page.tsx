import Link from 'next/link';
import { Badge, Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import { CERT_KIND as KIND_AR, CERT_STATUS } from '@/lib/labels';
import { can } from '@/lib/me';
import { ApprovalBox, RequestCertificate, type Pending, type Signer } from './CertForms';

interface Row { id: string; serial: string; status: string; kind: string; title: string; student: string; center: string; created_at: string; issued_at: string | null; related: string | null }
const SORTS = { date: 'التاريخ', student: 'الطالب', title: 'الشهادة', center: 'المركز', status: 'الحالة' } as const;
type Sort = keyof typeof SORTS;

/** الشهادات (المرحلة 8): الطلب من المؤهَّلين، والسجل بالفرز */
export default async function CertificatesPage({ searchParams }: { searchParams: Promise<{ sort?: string; dir?: string }> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  const [{ data: list }, { data: tpls }, { data: studs }] = await Promise.all([
    supabase.rpc('list_certificates', { p_limit: 500 }),
    supabase.rpc('active_certificate_templates'),
    supabase.from('students').select('id, profiles!students_profile_id_fkey(full_name)').limit(1000),
  ]);
  const rows = (list ?? []) as Row[];
  const sort: Sort = sp.sort && sp.sort in SORTS ? (sp.sort as Sort) : 'date';
  const dir = sp.dir === 'asc' ? 'asc' : sp.dir === 'desc' ? 'desc' : sort === 'date' ? 'desc' : 'asc';
  const key = (r: Row) => (sort === 'date' ? r.created_at : sort === 'status' ? r.status : r[sort]);
  rows.sort((a, b) => (dir === 'asc' ? 1 : -1) * String(key(a)).localeCompare(String(key(b)), 'ar'));
  const head = (s: Sort) => (
    <Link href={`/certificates?sort=${s}&dir=${sort === s && dir === 'asc' ? 'desc' : 'asc'}`} className="hover:underline">
      {SORTS[s]} {sort === s ? (dir === 'asc' ? '▲' : '▼') : ''}
    </Link>
  );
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
  const manage = me.global_roles.some((r) => r === 'admin' || r === 'general_supervisor' || r === 'secretary');

  return (
    <>
      <PageHeader
        title="الشهادات"
        subtitle="يطلبها مشرف المركز للناجحين، وتصدر بموافقة الإدارة بختم يُتحقق منه"
        actions={manage ? <Link href="/certificates/settings" className="text-sm font-bold text-primary-container hover:underline">القوالب والموقّعون</Link> : null}
      />
      <div className="space-y-5">
        {approval ? (
          <Card title={`بانتظار الموافقة (${approval.pending.length})`}>
            <ApprovalBox pending={approval.pending} signatories={approval.signatories} />
          </Card>
        ) : null}
        {(tpls as unknown[] | null)?.length ? (
          <Card title="طلب شهادة">
            <RequestCertificate templates={(tpls ?? []) as { id: string; name: string; kind: string; title: string }[]} students={students} />
          </Card>
        ) : null}
        <Card title="سجل الشهادات">
          {rows.length ? (
            <Table head={['الرقم', head('student'), head('title'), head('center'), head('date'), head('status')]}>
              {rows.map((r) => {
                const st = CERT_STATUS[r.status] ?? { label: r.status, tone: 'gray' as const };
                return (
                  <tr key={r.id}>
                    <td className={`${td} text-xs tabular-nums`} dir="ltr">
                      <Link href={`/certificates/${r.id}`} className="font-bold text-primary-container hover:underline">
                        {r.serial}
                      </Link>
                    </td>
                    <td className={`${td} font-bold`}>{r.student}</td>
                    <td className={td}>
                      {r.title} <span className="text-xs text-ink-muted">({KIND_AR[r.kind]}{r.related ? ` · ${r.related}` : ''})</span>
                    </td>
                    <td className={td}>{r.center}</td>
                    <td className={`${td} text-xs tabular-nums`}>{new Date(r.created_at).toLocaleDateString('ar-EG')}</td>
                    <td className={td}>
                      <Badge tone={st.tone}>{st.label}</Badge>
                    </td>
                  </tr>
                );
              })}
            </Table>
          ) : (
            <Empty>لا شهادات بعد.</Empty>
          )}
        </Card>
      </div>
    </>
  );
}
