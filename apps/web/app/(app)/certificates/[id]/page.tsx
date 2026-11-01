import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, Card, Notice, PageHeader } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { CERT_KIND as KIND_AR, CERT_STATUS } from '@/lib/labels';
import { IssueButton, RevokePanel, SignPanel } from '../CertForms';

interface Detail {
  id: string; serial: string; status: string; student: string; center: string; verify_code: string; created_at: string; issued_at: string | null;
  template_snapshot: { title: string; kind: string }; data_snapshot: Record<string, string | number | null>; justification: string | null;
  decision_note: string | null; revoke_reason: string | null; public_name_hidden: boolean; has_pdf: boolean; can_revoke: boolean;
}
interface Workflow { id: string; status: string; current_step: number; version: number; steps: { step_no: number; name: string }[]; my_mode: string | null; cycle: number; actions: { step_no: number; cycle: number; action: string; actor_name: string | null; at: string }[] }

export default async function CertificatePage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase } = await requireSession();
  const [{ data }, { data: wfData }] = await Promise.all([
    supabase.rpc('certificate_detail', { p_cert: id }),
    supabase.rpc('get_workflow', { p_entity_type: 'certificate', p_entity_id: id }),
  ]);
  if (!data) notFound();
  const c = data as Detail;
  const wf = (wfData ?? null) as Workflow | null;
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
            {c.data_snapshot.grade ? <div><dt className="text-gold-700">التقدير</dt><dd className="font-bold text-navy">{String(c.data_snapshot.grade)} ({String(c.data_snapshot.score ?? '')})</dd></div> : null}
            <div><dt className="text-gold-700">تاريخ الإصدار</dt><dd className="font-bold text-navy">{c.issued_at ? new Date(c.issued_at).toLocaleDateString('ar-EG') : '—'}</dd></div>
          </dl>
          {c.decision_note ? <div className="mt-3"><Notice kind="info">ملاحظة: {c.decision_note}</Notice></div> : null}
          {c.revoke_reason ? <div className="mt-3"><Notice kind="error">أُلغيت: {c.revoke_reason}</Notice></div> : null}
        </Card>

        {wf ? (
          <Card title="التوقيعات">
            <ol className="space-y-1 text-sm">
              {wf.steps.map((s) => {
                const a = wf.actions.filter((x) => x.step_no === s.step_no && x.cycle === wf.cycle).at(-1);
                return (
                  <li key={s.step_no}>
                    <b className="text-navy">{s.name}</b>:{' '}
                    {a ? `${a.action === 'approve' ? 'وقّع' : 'رفض'} ${a.actor_name ?? ''} · ${new Date(a.at).toLocaleDateString('ar-EG')}` : wf.status === 'in_progress' && s.step_no === wf.current_step ? 'بانتظار التوقيع' : '—'}
                  </li>
                );
              })}
            </ol>
            {wf.status === 'in_progress' && wf.my_mode ? (
              <div className="mt-4">
                <SignPanel certId={c.id} instance={wf.id} step={wf.current_step} version={wf.version} />
              </div>
            ) : null}
          </Card>
        ) : null}

        {c.status === 'rendering' ? (
          <Card title="الإصدار">
            <p className="mb-3 text-sm text-ink-muted">اكتملت التوقيعات؛ يرسم الخادم الشهادة ويختمها.</p>
            <IssueButton certId={c.id} />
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
