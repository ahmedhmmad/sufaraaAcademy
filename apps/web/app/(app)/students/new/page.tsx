import { getTeachingKinds } from '@/lib/server/teaching-kinds';
import { circleLabel } from '@/lib/circle-label';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { btnPrimary, Card, PageHeader } from '@/components/ui';
import { can, centersWith, isAttendanceManager, screenHidden, studentsView } from '@/lib/me';
import { loadTeacherFormOptions } from '@/lib/server/teacher-student-form';
import { TeacherAddStudent } from '../TeacherAddStudent';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { getTemplate } from '@/lib/server/template';
import { FigmaStudentNew } from './FigmaStudentNew';

/** إضافة طالب: صفحة كاملة بتصميم Figma (D76). في القالب الكلاسيكي تُستعمل النموذج داخل قائمة الطلاب. */
export default async function NewStudentPage() {
  const { supabase, me } = await requireSession();
  // المعلم وحده (D147): يضيف طالباً في حلقته بنموذجه
  if ((me.memberships.some((m) => m.role === 'teacher') && !isAttendanceManager(me)) || studentsView(me) === 'own') {
    const opts = await loadTeacherFormOptions(supabase, me.profile.id);
    // D186: بلا حلقة يفتتح حلقته أولاً إن كانت له الصلاحية
    if (!opts.circles.length) {
      const kinds = await getTeachingKinds(supabase);
      const openHifz = can(me, 'circles.teacher_open') && kinds.includes('hifz');
      const askCourse = can(me, 'courses.request') && kinds.includes('course');
      if (!openHifz && !askCourse) notFound();
      return (
        <>
          <PageHeader title="إضافة طالب" />
          <Card>
            <p className="mb-4 text-ink">ليست لك حلقة ولا دورة بعد. ابدأ بفتحها، ثم أضف طلابها.</p>
            <div className="flex flex-wrap gap-3">
              {openHifz ? <Link href="/circles/open" className={btnPrimary}>افتتاح حلقة تحفيظ</Link> : null}
              {askCourse ? <Link href="/course-requests/new" className={btnPrimary}>إضافة دورة جديدة</Link> : null}
            </div>
          </Card>
        </>
      );
    }
    return (
      <>
        <PageHeader title="إضافة طالب" />
        <TeacherAddStudent {...opts} />
      </>
    );
  }
  if (!can(me, 'users.create_student') || screenHidden(me, 'students')) notFound(); // D159
  if ((await getTemplate()) !== 'figma') redirect('/students');

  const [{ data: centers }, { data: circles }] = await checkedAll([
    supabase.from('centers').select('id, name').eq('active', true).order('name'),
    supabase.from('circles').select('id, name, type, programs, default_program, sub_code, group_note, center_id, centers(name), course:program_id(code, name)').eq('active', true).order('name'),
  ]);
  const scope = centersWith(me, 'users.create_student');
  const allowed = (centers ?? []).filter((c) => scope === 'all' || scope.includes(c.id));
  const circleRows = (circles ?? [])
    .filter((c) => allowed.some((x) => x.id === c.center_id))
    .map((c) => {
      const course = c.course as unknown as { code: string | null; name: string } | null;
      return {
        id: c.id as string,
        // الاسم مع رمزه وصفّه، كما في صفحات المشرف (لتمييز الدورات المتشابهة)
        name: circleLabel([c.name, c.sub_code].filter(Boolean).join(' '), c.group_note),
        center: c.center_id as string,
        type: c.type as 'hifz' | 'course',
        programs: (c.programs as string[] | null) ?? [],
        default_program: (c.default_program as string | null) ?? null,
        course: course ? [course.code, course.name].filter(Boolean).join(' ') : null,
      };
    });

  return (
    <>
      <PageHeader title="إضافة طالب" subtitle="إنشاء ملف شخصي وتعليمي جديد ضمن سجلات الأكاديمية" />
      <FigmaStudentNew centers={allowed} circles={circleRows} />
    </>
  );
}
