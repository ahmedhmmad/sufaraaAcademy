import Link from 'next/link';
import { Card, PageHeader } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import { MfaSettings } from './MfaSettings';

// أمان الحساب لكل مستخدم: تغيير كلمة المرور، والتحقق بخطوتين الاختياري (D77)
export default async function SecurityPage() {
  await requireSession();
  return (
    <>
      <PageHeader title="أمان الحساب" subtitle="كلمة المرور والتحقق بخطوتين لحسابك أنت" />
      <div className="space-y-5">
        <Card title="التحقق بخطوتين (اختياري)">
          <p className="mb-4 text-sm leading-7 text-ink-muted">
            يحمي حسابك برمز من تطبيق مصادقة على هاتفك إضافةً إلى كلمة المرور. اختياري: تفعّله أو تعطّله متى شئت، ولا يتوقف عليه
            دخولك ولا صلاحياتك. بعد التفعيل يُطلب الرمز عند كل دخول جديد، ولا يُعطَّل إلا برمز صحيح من التطبيق.
          </p>
          <MfaSettings />
        </Card>
        <Card title="كلمة المرور">
          <p className="mb-4 text-sm leading-7 text-ink-muted">يتطلب التغيير كلمة المرور الحالية، وتُنهى جلساتك على الأجهزة الأخرى بعده.</p>
          <Link href="/change-password" className="text-sm font-bold text-primary-container underline">
            تغيير كلمة المرور
          </Link>
        </Card>
      </div>
    </>
  );
}
