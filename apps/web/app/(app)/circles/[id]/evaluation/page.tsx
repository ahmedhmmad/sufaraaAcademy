import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, Notice, PageHeader } from '@/components/ui';
import { enforceCircleRoute } from '@/lib/server/circle-route';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { loadCourseSheet } from './load';
import { SheetEditor } from './SheetEditor';

/** تقييم الدورة (D168، spec/68): كشف بالعلامة النظرية وتقدير لجنة الاختبار وأعضاء اللجنة، ويُصدَّر Excel وPDF فتُوقَف الدورة. */
export default async function CourseEvaluationPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase } = await requireSession();
  const { data: course } = await supabase.from('courses').select('id').eq('circle_id', id).maybeSingle();
  if (!course) notFound();
  await enforceCircleRoute('course');
  const sheet = await loadCourseSheet(supabase, id);
  if (!sheet) {
    return (
      <>
        <PageHeader title="تقييم الدورة" />
        <Notice kind="error">لا تملك صلاحية الاطلاع على تقييم هذه الدورة.</Notice>
      </>
    );
  }
  return (
    <>
      <PageHeader
        title={`تقييم الدورة: ${sheet.course.title}`}
        subtitle={`${sheet.students.length} طالب · ${sheet.center}`}
        actions={
          <span className="flex items-center gap-4">
            {sheet.course.stopped_at ? <Badge tone="gray">موقوفة</Badge> : null}
            <Link href={`/courses/${id}`} className="text-sm font-bold text-primary-container hover:underline">
              رجوع إلى الدورة
            </Link>
          </span>
        }
      />
      <SheetEditor sheet={sheet} />
    </>
  );
}
