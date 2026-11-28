import { LearningHeading } from '@/components/learning/LearningWorkspace';
import Link from 'next/link';
import { can } from '@/lib/me';
import { meetingProvidersConfigured } from '@/lib/server/learning-meeting';
import { requireSession } from '@/lib/server/session';
import { LearningSchedule, type Schedule, type WhatsAppPreference } from './schedule';

export default async function LearningSchedulePage() {
  const { supabase, me } = await requireSession();
  const [schedule, preference] = await Promise.all([
    supabase.rpc('learning_schedule'),
    supabase.rpc('learning_whatsapp_preference', { p_enabled: null, p_timezone: null }),
  ]);
  if (schedule.error || preference.error) throw new Error('Unable to load the learning schedule');
  return (
    <div className="space-y-5">
      <LearningHeading title="مواعيد التعلّم" actions={can(me, 'settings.manage')
        ? <>
          <Link href="/elrean/schedule/manage" className="rounded-lg border border-line px-4 py-2 text-sm font-bold text-navy">إدارة مواعيد المجموعات</Link>
          <Link href="/elrean/settings" className="rounded-lg border border-line px-4 py-2 text-sm font-bold text-navy">إعدادات اللقاءات</Link>
        </>
        : undefined} />
      <LearningSchedule data={schedule.data as Schedule} preference={preference.data as WhatsAppPreference} configured={meetingProvidersConfigured()} />
    </div>
  );
}
