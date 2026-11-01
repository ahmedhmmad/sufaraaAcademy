import Link from 'next/link';
import { Badge, Card, Notice, PageHeader } from '@/components/ui';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { getTemplate } from '@/lib/server/template';
import { TemplateForm } from './TemplateForm';

interface Policy {
  mfa_enforced: boolean;
  mfa_mode: string;
}

export default async function SettingsPage() {
  const { supabase, me } = await requireSession();
  if (!can(me, 'settings.manage')) {
    return (
      <>
        <PageHeader title="الإعدادات" />
        <Notice kind="error">إعدادات النظام للإدارة (المدير والمشرف العام والسكرتير).</Notice>
      </>
    );
  }
  const { data, error } = await supabase.rpc('get_security_policy');
  if (error) throw new Error(error.message);
  const policy = data as Policy;
  const template = await getTemplate();

  return (
    <>
      <PageHeader title="الإعدادات" subtitle="القالب وسياسات الأمان على مستوى الأكاديمية" />
      <div className="space-y-5">
        <Card title="مسارات الاعتماد">
          <p className="text-sm leading-7 text-ink-muted">
            من يعتمد الطلبيات وبأي ترتيب، وأنواع الطلبيات:{' '}
            <Link href="/settings/workflows" className="font-bold text-primary-container underline">
              إدارة المسارات
            </Link>
          </p>
        </Card>
        <Card title="قالب التصميم">
          <p className="mb-4 text-sm leading-7 text-ink-muted">يغيّر الشكل فقط (الألوان والأسطح)؛ طريقة العمل والصلاحيات والبيانات كما هي. يسري على كل المستخدمين فور الاعتماد، ويمكن الرجوع في أي وقت.</p>
          <TemplateForm current={template} />
        </Card>
        <Card title="المصادقة الثنائية (MFA)" action={<Badge tone="gray">{policy.mfa_enforced ? 'إلزامية' : 'اختيارية لكل مستخدم'}</Badge>}>
          <p className="text-sm leading-7 text-ink-muted">
            المصادقة الثنائية اختيارية (D77): كل مستخدم يفعّلها لحسابه أو يعطّلها من صفحة{' '}
            <Link href="/security" className="font-bold text-primary-container underline">
              أمان الحساب
            </Link>
            ، ولا يتوقف عليها الدخول ولا الصلاحيات ولا العمليات الإدارية. من فقد جهاز المصادقة يُعاد تعيينه من ملفه (إعادة تعيين MFA).
          </p>
        </Card>
      </div>
    </>
  );
}
