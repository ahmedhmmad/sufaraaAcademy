import { LearningHeading } from '@/components/learning/LearningWorkspace';
import { Badge, Empty } from '@/components/ui';
import { LearningIcon } from '@/components/learning/LearningIcon';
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
      <LearningHeading title="دوراتي" actions={
        <Link href="/elrean/catalog" className="inline-flex min-h-11 items-center gap-2 rounded-xl border border-line bg-white px-4 font-extrabold text-navy hover:border-gold">
          استكشف الدورات <LearningIcon name="arrow" size={18} />
        </Link>
      } />
      {periods.length ? (
        <div className="grid gap-4 md:grid-cols-2">
          {periods.map((period) => (
            <article key={period.id} className="overflow-hidden rounded-2xl border border-line bg-white">
              <div className="flex flex-wrap items-center justify-between gap-3 bg-navy-900 px-5 py-4 text-white">
                <h2 className="inline-flex items-center gap-3 text-lg font-extrabold"><LearningIcon name="book" /> {period.course}</h2>
                <Badge tone={period.active ? 'green' : 'gray'}>{period.active ? 'اشتراك نشط' : 'اشتراك غير نشط'}</Badge>
              </div>
              <div className="p-5">
                <dl className="grid grid-cols-2 gap-2 text-sm text-ink-muted">
                  <dt>الطالب</dt><dd className="font-bold text-navy">{period.student}</dd>
                  <dt>بداية الاشتراك</dt><dd><bdi>{period.start}</bdi></dd>
                  <dt>تاريخ الانتهاء</dt><dd><bdi>{period.end}</bdi></dd>
                </dl>
                {period.active && <Link href="/elrean/schedule" className="mt-5 inline-flex min-h-11 items-center gap-2 rounded-xl bg-navy px-4 text-sm font-extrabold text-white hover:bg-navy-900">
                  عرض المواعيد <LearningIcon name="arrow" size={18} />
                </Link>}
              </div>
            </article>
          ))}
        </div>
      ) : <Empty>لا توجد اشتراكات تعلّم مسجّلة لهذا الحساب.</Empty>}
    </div>
  );
}
