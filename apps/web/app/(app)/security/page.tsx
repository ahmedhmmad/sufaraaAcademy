import Link from 'next/link';
import { Card, PageHeader } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import { MfaSettings } from './MfaSettings';
import { MySignature, type MySignatureState } from './MySignature';

// أمان الحساب لكل مستخدم: تغيير كلمة المرور، والتحقق بخطوتين الاختياري (D77)، و«توقيعي» للموظفين (D126)
export default async function SecurityPage() {
  const { supabase } = await requireSession();
  const { data: sig } = await supabase.rpc('my_signature');
  const signature = sig as MySignatureState | null;
  return (
    <>
      <PageHeader title="أمان الحساب" subtitle="كلمة المرور والتحقق بخطوتين وتوقيعك لحسابك أنت" />
      <div className="space-y-5">
        <Card title="التحقق بخطوتين (اختياري)">
          <p className="mb-4 text-sm leading-7 text-ink-muted">
            يحمي حسابك برمز من تطبيق مصادقة على هاتفك إضافةً إلى كلمة المرور. اختياري: تفعّله أو تعطّله متى شئت، ولا يتوقف عليه
            دخولك ولا صلاحياتك. بعد التفعيل يُطلب الرمز عند كل دخول جديد، ولا يُعطَّل إلا برمز صحيح من التطبيق.
          </p>
          <MfaSettings />
        </Card>
        {signature?.can_upload ? (
          <div id="signature">
            <Card title="توقيعي">
              <p className="mb-4 text-sm leading-7 text-ink-muted">
                توقيعك يظهر في الكتب والمحاضر والشهادات <b>التي تعتمدها أنت بنفسك فقط</b>، وتحته رقم المستند ورمز التحقق. لا يراه أحد غيرك،
                ولا الإدارة؛ ويصلك إشعار عند كل تغيير له وعند كل استعمال. الرفع والحذف بكلمة المرور.
              </p>
              <MySignature state={signature} />
            </Card>
          </div>
        ) : null}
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
