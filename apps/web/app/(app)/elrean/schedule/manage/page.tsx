import { LearningHeading } from '@/components/learning/LearningWorkspace';
import { notFound } from 'next/navigation';
import Link from 'next/link';
import { Card, Empty } from '@/components/ui';
import { SetUp } from '@/components/UpTarget';
import { requireSession } from '@/lib/server/session';
import { can } from '@/lib/me';
import { UUID_RE } from '@/lib/uuid';
import { ManageGroupSchedule, type GroupScheduleData } from './ManageGroupSchedule';

export default async function ManageSchedulePage({ searchParams }: { searchParams: Promise<{ circle?: string }> }) {
  const { supabase, me } = await requireSession();
  if (!can(me, 'settings.manage')) notFound();
  const { circle } = await searchParams;
  if (circle && !UUID_RE.test(circle)) notFound();
  const { data, error } = await supabase.rpc('learning_admin_schedule', { p_circle: circle || null });
  if (error?.code === '42501') notFound();
  if (error) throw new Error('Unable to load the group schedule');
  const schedule = data as GroupScheduleData;
  const group = schedule.circles.find((item) => item.id === circle);
  return (
    <div className="space-y-4">
      <SetUp href={group ? '/elrean/schedule/manage' : '/elrean/schedule'} label={group ? 'مجموعات التعلّم' : 'مواعيد التعلّم'} />
      <LearningHeading title={group ? group.name : 'إدارة مواعيد المجموعات'} subtitle={group?.center} />
      {group ? <ManageGroupSchedule key={group.id} circle={group.id} data={schedule} /> : (
        <Card title="المجموعات المتاحة للجدولة">
          {schedule.circles.length ? <ul className="grid gap-3 md:grid-cols-2">
            {schedule.circles.map((item) => <li key={item.id}>
              <Link href={`?circle=${item.id}`} className="flex flex-col rounded-lg border border-line p-3 hover:bg-navy-50">
                <strong className="text-sm text-navy">{item.name}</strong><span className="text-sm text-ink-muted">{item.center}</span>
              </Link>
            </li>)}
          </ul> : <Empty>لا توجد مجموعات نشطة للتعلّم عن بُعد ضمن صلاحياتك.</Empty>}
        </Card>
      )}
    </div>
  );
}
