import { notFound } from 'next/navigation';
import { Card, PageHeader } from '@/components/ui';
import type { CourseRequest, CourseRequestCenter } from '@/lib/course-request';
import { UUID_RE } from '@/lib/uuid';
import { requireSession } from '@/lib/server/session';
import { CourseRequestForm } from './CourseRequestForm';

export default async function NewCourseRequestPage({ searchParams }: { searchParams: Promise<{ center?: string; edit?: string }> }) {
  const { center, edit } = await searchParams;
  const { supabase } = await requireSession();
  const { data, error } = await supabase.rpc('course_request_options');
  if (error) throw error;
  const centers = (data ?? []) as CourseRequestCenter[];
  if (!centers.length) notFound();

  let current: CourseRequest | undefined;
  if (edit) {
    if (!UUID_RE.test(edit)) notFound();
    const r = await supabase.rpc('get_course_request', { p_id: edit });
    current = (r.data ?? undefined) as CourseRequest | undefined;
    if (!current || current.status !== 'returned') notFound();
  }
  const usable = centers.some((c) => c.programs.length);
  return (
    <>
      <PageHeader title={current ? 'تعديل طلب الدورة' : 'إضافة دورة جديدة'} subtitle="يصل الطلب إلى مشرف مركزك ثم مدير قسم الدورات" />
      {usable ? (
        <CourseRequestForm centers={centers} current={current} initialCenter={centers.some((c) => c.id === center) ? center : undefined} />
      ) : (
        <Card>
          <p className="text-ink">لم يُسمح لمركزك بأي برنامج دورة بعد. راجع مشرف المركز.</p>
        </Card>
      )}
    </>
  );
}
