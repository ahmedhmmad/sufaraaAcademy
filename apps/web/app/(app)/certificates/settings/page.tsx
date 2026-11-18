import { Notice, PageHeader, Card } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import { SignaturesOverview, SignatoriesEditor, TemplateEditor, type SignatureRow, type Signatory, type Template } from './SettingsForms';

/** قوالب الشهادات والموقّعون (الإدارة، D91) */
export default async function CertificateSettingsPage() {
  const { supabase } = await requireSession();
  const { data, error } = await supabase.rpc('certificate_admin_data');
  if (error) {
    return (
      <>
        <PageHeader title="القوالب والموقّعون" />
        <Notice kind="error">هذه الصفحة للإدارة.</Notice>
      </>
    );
  }
  const d = data as { templates: Template[]; signatories: Signatory[] };
  const { data: sigs } = await supabase.rpc('signatures_overview');
  const { data: staff } = await supabase.from('profiles').select('id, full_name').eq('account_kind', 'staff').eq('active', true).order('full_name').limit(1000);
  return (
    <>
      <PageHeader title="القوالب والموقّعون" subtitle="نص كل شهادة وموقّعوها بالترتيب. التوقيع يرفعه صاحبه من «توقيعي» ولا يراه غيره (D126)" />
      <div className="space-y-5">
        <Card title="الموقّعون">
          <SignatoriesEditor signatories={d.signatories} staff={(staff ?? []) as { id: string; full_name: string }[]} />
        </Card>
        <Card title="تواقيع الموظفين">
          <p className="mb-3 text-sm text-ink-muted">الحالة فقط: لا تُعرض الصور لأحد غير أصحابها. الإيقاف للطوارئ (ترك العمل أو الاشتباه) ويُبلَّغ صاحبه.</p>
          <SignaturesOverview rows={(sigs as SignatureRow[] | null) ?? []} />
        </Card>
        {d.templates.map((t) => (
          <Card key={t.id} title={t.name}>
            <TemplateEditor initial={t} signatories={d.signatories.filter((s) => s.active)} />
          </Card>
        ))}
        <Card title="قالب جديد">
          <TemplateEditor signatories={d.signatories.filter((s) => s.active)} />
        </Card>
      </div>
    </>
  );
}
