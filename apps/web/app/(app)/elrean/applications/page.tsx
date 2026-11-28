import { LearningHeading } from '@/components/learning/LearningWorkspace';
import Link from 'next/link';
import { Badge, Card, Empty } from '@/components/ui';
import { applicationFee, applicationStatus, type LearningApplication } from '@/lib/learning-applications';
import { requireSession } from '@/lib/server/session';
import { ApplicationForm } from './ApplicationForm';

export default async function MyApplicationsPage() {
  const { supabase } = await requireSession();
  const { data, error } = await supabase.rpc('my_learning_applications');
  if (error) throw new Error('Unable to load applications');
  const applications = (data ?? []) as (LearningApplication & { can_cancel: boolean })[];
  return (
    <div className="space-y-4">
      <LearningHeading title="طلبات التحاقي" actions={<Link href="/elrean/catalog" className="text-sm font-bold text-navy underline">كتالوج الدورات</Link>} />
      {!applications.length ? <Empty>لا توجد طلبات التحاق لهذا الحساب.</Empty> : (
        <div className="grid gap-4 md:grid-cols-2">
          {applications.map((app) => (
            <Card key={app.id} title={app.course} action={<Badge tone={app.status === 'active' ? 'green' : 'gray'}>{applicationStatus[app.status]}</Badge>}>
              <p className="mb-2 text-sm text-ink-muted">{app.student} · {applicationFee(app)}</p>
              {app.note && <p className="mb-2 whitespace-pre-line text-sm">{app.note}</p>}
              {app.status === 'active' && <Link href="/elrean/my-courses" className="text-sm font-bold text-navy underline">فتح دوراتي</Link>}
              {app.can_cancel && <ApplicationForm id={app.id} operation="cancel" label="إلغاء الطلب" />}
            </Card>
          ))}
        </div>
      )}
    </div>
  );
}
