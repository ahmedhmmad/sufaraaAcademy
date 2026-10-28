import { Badge, Card, Notice, PageHeader } from '@/components/ui';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { MfaPolicyForm } from './MfaPolicyForm';
import { TemplateForm } from './TemplateForm';

interface Policy {
  mfa_enforced: boolean;
  reason: string | null;
  updated_at: string | null;
}

export default async function SettingsPage() {
  const { supabase, me } = await requireSession();
  if (!can(me, 'settings.manage')) {
    return (
      <>
        <PageHeader title="الإعدادات" />
        <Notice kind="error">إعدادات النظام للمدير فقط.</Notice>
      </>
    );
  }
  const { data, error } = await supabase.rpc('get_security_policy');
  if (error) throw new Error(error.message);
  const policy = data as Policy;
  const { data: tpl } = await supabase.rpc('get_ui_template');
  const template = tpl === 'figma' ? 'figma' : 'classic';

  return (
    <>
      <PageHeader title="الإعدادات" subtitle="القالب وسياسات الأمان على مستوى الأكاديمية" />
      <div className="space-y-5">
        <Card title="قالب التصميم">
          <p className="mb-4 text-sm leading-7 text-ink-muted">يغيّر الشكل فقط (الألوان والأسطح)؛ طريقة العمل والصلاحيات والبيانات كما هي. يسري على كل المستخدمين فور الاعتماد، ويمكن الرجوع في أي وقت.</p>
          <TemplateForm current={template} />
        </Card>
        <Card title="المصادقة الثنائية (MFA)" action={<Badge tone={policy.mfa_enforced ? 'green' : 'amber'}>{policy.mfa_enforced ? 'مفعّلة' : 'معطّلة'}</Badge>}>
          <p className="mb-4 text-sm leading-7 text-ink-muted">
            عند التفعيل: يُلزَم كل صاحب دور عام (المدير والمشرفون والسكرتير والمحاسب) بتسجيل تطبيق مصادقة، وتتطلب الصلاحيات الحساسة (المالية والإعدادات والصلاحيات) جلسة موثّقة بالرمز.
            عند التعطيل: لا يُطلب الرمز لهذه الأدوار ولا تُشترط جلسة موثّقة للصلاحيات الحساسة، وهذا يخفّض الحماية لو سُرقت كلمة مرور حساب إداري. يُسجَّل كل تغيير مع سببه في سجل التدقيق.
          </p>
          {policy.reason ? (
            <p className="mb-4 text-sm text-ink-muted">
              آخر سبب مسجَّل: {policy.reason}
              {policy.updated_at ? ` — ${new Date(policy.updated_at).toLocaleString('ar-EG', { dateStyle: 'medium', timeStyle: 'short' })}` : ''}
            </p>
          ) : null}
          <MfaPolicyForm enforced={policy.mfa_enforced} />
        </Card>
      </div>
    </>
  );
}
