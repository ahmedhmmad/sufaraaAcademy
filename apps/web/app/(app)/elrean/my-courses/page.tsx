import { Badge, Card, Empty, PageHeader } from '@/components/ui';
import Link from 'next/link';
import { requireSession } from '@/lib/server/session';

type LearningPeriod = { id: string; course: string; student: string; start: string; end: string; active: boolean };

export default async function MyCoursesPage() {
  const { supabase } = await requireSession();
  const { data, error } = await supabase.rpc('my_learning_subscriptions');
  if (error) throw new Error(error.message);
  const periods = (data ?? []) as LearningPeriod[];

  return (
    <div className="space-y-5">
      <PageHeader title="دوراتي" />
      <Link href="/elrean/schedule" className="inline-block text-sm font-bold text-navy hover:underline">الأوقات المتاحة وحجوزات الحصص</Link>
      {periods.length ? (
        <div className="grid gap-4 md:grid-cols-2">
          {periods.map((period) => (
            <Card key={period.id} title={period.course} action={<Badge tone={period.active ? 'green' : 'gray'}>{period.active ? 'اشتراك نشط' : 'اشتراك غير نشط'}</Badge>}>
              <dl className="grid grid-cols-2 gap-2 text-sm">
                <dt>الطالب</dt><dd className="font-bold">{period.student}</dd>
                <dt>بداية الاشتراك</dt><dd><bdi>{period.start}</bdi></dd>
                <dt>تاريخ الانتهاء</dt><dd><bdi>{period.end}</bdi></dd>
              </dl>
            </Card>
          ))}
        </div>
      ) : <Empty>لا توجد اشتراكات تعلّم مسجّلة لهذا الحساب.</Empty>}
    </div>
  );
}
