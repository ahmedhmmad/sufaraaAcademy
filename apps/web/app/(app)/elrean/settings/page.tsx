import { notFound } from 'next/navigation';
import { Card, Empty, PageHeader } from '@/components/ui';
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
      <PageHeader title="إعدادات اللقاءات" subtitle="اختيار المزوّد وربط حسابات المعلمين لإنشاء روابط الحصص تلقائيًا" />
      <Card title="مزوّد اللقاءات"><ProviderForm key={provider} current={provider} /></Card>
      <Card title="حالة الربط">
        <dl className="grid gap-2 text-sm sm:grid-cols-2">
          {(['google_meet', 'zoom'] as const).map((item) => (
            <div key={item}>
              <dt className="font-bold text-navy">{meetingProviderName[item]}</dt>
              <dd>{configured[item] ? 'الاعتماد مثبّت' : 'بانتظار إعداد الاعتماد'} · {teachers.filter((teacher) => teacher[item]).length} من {teachers.length} معلمًا مرتبطًا</dd>
            </div>
          ))}
        </dl>
      </Card>
      {review_count > 0 && <p role="status" className="text-sm text-bad-fg">عدد اللقاءات التي يتطلّب رابطها مراجعة: {review_count}</p>}
      <Card title="ربط حساب المعلم">
        {teachers.length ? <HostForm teachers={teachers} current={provider} /> : <Empty>يظهر هنا المعلمون الذين لديهم عضوية تدريس نشطة.</Empty>}
      </Card>
    </div>
  );
}
