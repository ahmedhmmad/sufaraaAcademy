import { notFound } from 'next/navigation';
import { PageHeader } from '@/components/ui';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import type { OpenCircleCenter } from '@/lib/teacher-open-circle';
import type { VacantCircle } from '@/lib/vacant-circle';
import { PreviousCircles } from './PreviousCircles';
import { TeacherCircleForm } from './TeacherCircleForm';

/** D186: المعلم يفتتح حلقة تحفيظ في مركزه (circles.teacher_open)، ويصير معلمها الرئيسي. */
export default async function OpenCirclePage({ searchParams }: { searchParams: Promise<{ center?: string }> }) {
  const { center } = await searchParams;
  const { supabase, me } = await requireSession();
  if (!can(me, 'circles.teacher_open')) notFound();
  const [{ data, error }, { data: vacant, error: vacantError }] = await Promise.all([
    supabase.rpc('teacher_open_circle_options'),
    supabase.rpc('teacher_vacant_circles'),
  ]);
  if (error) throw error;
  if (vacantError) throw vacantError;
  const centers = (data as OpenCircleCenter[] | null) ?? [];
  if (!centers.length) notFound();
  const previous = (vacant as VacantCircle[] | null) ?? [];
  return (
    <>
      <PageHeader title="افتتاح حلقة تحفيظ" subtitle="تُفتح الحلقة فوراً وتكون معلمها الرئيسي، ثم تضيف طلابها" />
      {previous.length ? <PreviousCircles circles={previous} centerNames={Object.fromEntries(centers.map((c) => [c.id, c.name]))} /> : null}
      <TeacherCircleForm centers={centers} initialCenter={centers.some((c) => c.id === center) ? center : undefined} />
    </>
  );
}
