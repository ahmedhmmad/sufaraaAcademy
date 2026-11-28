import Link from 'next/link';
import { Card, PageHeader } from '@/components/ui';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';

export default async function LearningHome() {
  const { me } = await requireSession();
  const admin = can(me, 'settings.manage');
  const teacher = me.memberships.some((membership) => membership.role === 'teacher');

  return (
    <div className="space-y-5">
      <PageHeader title="التعلّم الإلكتروني" />
      <div className="grid gap-4 md:grid-cols-2">
        <Card title="كتالوج الدورات">
          <div className="flex flex-wrap gap-4 text-sm font-bold text-navy underline">
            <Link href="/elrean/catalog">عرض الكتالوج</Link>
            {admin && <Link href="/elrean/catalog/manage">إدارة عروض الدورات</Link>}
          </div>
        </Card>
        <Card title={admin ? 'طلبات الالتحاق' : 'طلبات التحاقي'}>
          <Link className="text-sm font-bold text-navy underline" href={admin ? '/elrean/applications/manage' : '/elrean/applications'}>
            {admin ? 'مراجعة الطلبات وتفعيل الاشتراكات' : 'متابعة الطلبات'}
          </Link>
        </Card>
        <Card title="مواعيد التعلّم">
          <p className="text-sm text-ink-muted">{teacher ? 'حدّد الأوقات التي يستطيع الطلاب الحجز فيها.' : 'اطّلع على الأوقات المتاحة وحجوزاتك.'}</p>
          <Link className="mt-3 inline-block text-sm font-bold text-navy underline" href="/elrean/schedule">فتح المواعيد</Link>
        </Card>
        {admin ? (
          <Card title="إعدادات اللقاءات">
            <p className="text-sm text-ink-muted">اضبط مزوّد اللقاءات وحسابات المعلمين المضيفين.</p>
            <Link className="mt-3 inline-block text-sm font-bold text-navy underline" href="/elrean/settings">فتح الإعدادات</Link>
          </Card>
        ) : (
          <Card title="دوراتي">
            <p className="text-sm text-ink-muted">اطّلع على اشتراكات التعلّم المسجّلة لحسابك.</p>
            <Link className="mt-3 inline-block text-sm font-bold text-navy underline" href="/elrean/my-courses">فتح دوراتي</Link>
          </Card>
        )}
      </div>
    </div>
  );
}
