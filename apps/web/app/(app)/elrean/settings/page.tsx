import { LearningHeading } from '@/components/learning/LearningWorkspace';
import { LearningIcon } from '@/components/learning/LearningIcon';
import { notFound } from 'next/navigation';
import { Card, Empty } from '@/components/ui';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { meetingProvidersConfigured } from '@/lib/server/learning-meeting';
import { meetingProviderName } from '@/lib/learning-meeting-provider';
import { HostForm, ProviderForm, type ActiveProvider, type TeacherHost } from './HostForm';

export default async function LearningSettingsPage() {
  const { supabase, me } = await requireSession();
  if (!can(me, 'settings.manage')) notFound();
  const { data, error } = await supabase.rpc('learning_meeting_settings');
  if (error) throw new Error('Unable to load learning settings');
  const { teachers, provider, review_count } = data as { teachers: TeacherHost[]; provider: ActiveProvider; review_count: number };
  const configured = meetingProvidersConfigured();
  return (
    <div className="space-y-5">
      <LearningHeading title="إعدادات اللقاءات" subtitle="اختيار المزوّد وربط حسابات المعلمين لإنشاء روابط الحصص تلقائيًا" />
      <Card title="حالة الربط">
        <dl className="grid gap-3 text-sm sm:grid-cols-2">
          {(['google_meet', 'zoom'] as const).map((item) => (
            <div key={item} className="grid grid-cols-[auto_1fr] items-start gap-3 rounded-xl border border-line bg-paper p-4">
              <span className="grid h-11 w-11 place-items-center rounded-xl bg-navy-50 text-navy"><LearningIcon name="video" /></span>
              <div>
                <dt className="font-extrabold text-navy"><bdi>{meetingProviderName[item]}</bdi></dt>
                <dd className="mt-1 text-ink-muted">{teachers.filter((teacher) => teacher[item]).length} من {teachers.length} معلمًا مرتبطًا</dd>
                <dd className="mt-2 w-fit rounded-full bg-gold-soft px-2.5 py-0.5 text-xs font-bold text-gold-700">
                  {configured[item] ? 'الاعتماد مثبّت' : 'بانتظار إعداد الاعتماد'}
                </dd>
              </div>
            </div>
          ))}
        </dl>
      </Card>
      {review_count > 0 && <p role="status" className="text-sm text-bad-fg">عدد اللقاءات التي يتطلّب رابطها مراجعة: {review_count}</p>}
      <Card title="مزوّد اللقاءات"><ProviderForm key={provider} current={provider} /></Card>
      <Card title="ربط حساب المعلم">
        {teachers.length ? <HostForm teachers={teachers} current={provider} /> : <Empty>يظهر هنا المعلمون الذين لديهم عضوية تدريس نشطة.</Empty>}
      </Card>
    </div>
  );
}
