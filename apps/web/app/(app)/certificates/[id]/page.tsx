import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, Card, Notice, PageHeader } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { CERT_KIND as KIND_AR, CERT_STATUS } from '@/lib/labels';
import { IssueButton, RerequestBox, RevokePanel, TemplateChange, type Rerequestable } from '../CertForms';

interface Detail {
  id: string; serial: string; status: string; student: string; center: string; verify_code: string; created_at: string; issued_at: string | null;
  template_snapshot: { title: string; kind: string }; data_snapshot: Record<string, string | number | null>; justification: string | null;
  decision_note: string | null; revoke_reason: string | null; public_name_hidden: boolean; has_pdf: boolean; can_revoke: boolean; approver: string | null; approved_at: string | null;
  can_change_template?: boolean; versions?: number; templates?: { id: string; name: string; title: string; current: boolean }[];
}

export default async function CertificatePage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase } = await requireSession();
  const { data } = await supabase.rpc('certificate_detail', { p_cert: id });
  if (!data) notFound();
  const c = data as Detail;
  // الشهادة المرفوضة من الإدارة: زر إعادة الطلب هنا أيضاً (لمن يملكه، والقاعدة تفرض الشروط)
  let rerequest: Rerequestable[] = [];
  if (c.status === 'rejected') {
    const { data: rr } = await supabase.rpc('rerequestable_certificates');
    rerequest = ((rr ?? []) as Rerequestable[]).filter((r) => r.id === c.id);
  }
  const st = CERT_STATUS[c.status] ?? { label: c.status, tone: 'gray' as const };
  return (
    <>
      <PageHeader
        title={`${c.template_snapshot.title}: ${c.student}`}
        subtitle={`${c.serial} · ${c.center}`}
        actions={
          <span className="flex items-center gap-4">
            <Badge tone={st.tone}>{st.label}</Badge>
            {c.has_pdf ? (
              <a href={`/api/v1/certificates/${c.id}/pdf`} className="text-sm font-bold text-gold-700 hover:underline">
                تنزيل PDF
              </a>
            ) : null}
            {c.status === 'issued' || c.status === 'revoked' ? (
              <Link href={`/verify/${c.verify_code}`} target="_blank" className="text-sm font-bold text-primary-container hover:underline">
                صفحة التحقق
              </Link>
            ) : null}
          </span>
        }
      />
      <div className="space-y-5">
        <Card>
          <dl className="grid gap-x-8 gap-y-2 text-sm sm:grid-cols-2">
            <div><dt className="text-gold-700">النوع</dt><dd className="font-bold text-navy">{KIND_AR[c.template_snapshot.kind]}</dd></div>
            <div><dt className="text-gold-700">عن</dt><dd className="font-bold text-navy">{String(c.data_snapshot.course ?? c.data_snapshot.exam ?? c.justification ?? '—')}</dd></div>
            {c.data_snapshot.grade ? <div><dt className="text-gold-700">التقدير</dt><dd className="font-bold text-navy">{String(c.data_snapshot.grade)}{c.data_snapshot.score == null ? '' : ` (${String(c.data_snapshot.score)})`}</dd></div> : null}
            <div><dt className="text-gold-700">صاحب الموافقة</dt><dd className="font-bold text-navy">{c.approver ?? '—'}</dd></div>
            <div><dt className="text-gold-700">تاريخ الإصدار</dt><dd className="font-bold text-navy">{c.issued_at ? new Date(c.issued_at).toLocaleDateString('ar-EG') : '—'}</dd></div>
          </dl>
          {c.decision_note ? <div className="mt-3"><Notice kind="info">ملاحظة: {c.decision_note}</Notice></div> : null}
          {c.revoke_reason ? <div className="mt-3"><Notice kind="error">أُلغيت: {c.revoke_reason}</Notice></div> : null}
        </Card>

        {rerequest.length ? (
          <Card title="إعادة طلب الشهادة">
            <p className="mb-3 text-sm text-ink-muted">رفضتها الإدارة وبقيت نتيجة الطالب وإنهاء برنامجه؛ أعد طلبها فتذهب إلى الإدارة مباشرة برقم جديد.</p>
            <RerequestBox items={rerequest} />
          </Card>
        ) : null}

        {c.status === 'rendering' ? (
          <Card title="الإصدار">
            <p className="mb-3 text-sm text-ink-muted">تمت الموافقة؛ يرسم الخادم الشهادة ويختمها.</p>
            <IssueButton certId={c.id} />
          </Card>
        ) : null}

        {c.can_change_template ? (
          <Card title={c.status === 'issued' ? 'إعادة الإصدار بقالب آخر' : 'قالب الشهادة'}>
            {c.versions ? <p className="mb-3 text-sm text-ink-muted">أُعيد إصدارها {c.versions} مرة؛ النسخ السابقة تبقى قابلة للتحقق.</p> : null}
            <TemplateChange certId={c.id} issued={c.status === 'issued'} templates={c.templates ?? []} />
          </Card>
        ) : null}

        {c.can_revoke ? (
          <Card title="الإلغاء والخصوصية">
            <RevokePanel certId={c.id} hidden={c.public_name_hidden} />
          </Card>
        ) : null}
      </div>
    </>
  );
}
