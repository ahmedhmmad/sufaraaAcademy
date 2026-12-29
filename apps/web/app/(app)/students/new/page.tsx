import { getTeachingKinds } from '@/lib/server/teaching-kinds';
import { circleLabel } from '@/lib/circle-label';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { btnGhost, btnPrimary, Card, PageHeader } from '@/components/ui';
import { can, centersWith, isAttendanceManager, screenHidden, studentsView } from '@/lib/me';
import { loadTeacherFormOptions } from '@/lib/server/teacher-student-form';
import { CircleStudents } from '../CircleStudents';
import type { CourseState } from '@/lib/course-states';
import type { TeacherFormCircle } from '../TeacherStudentForm';
import { KindTag } from '@/components/CircleKind';
import { UUID_RE } from '@/lib/uuid';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { getTemplate } from '@/lib/server/template';
import { FigmaStudentNew } from './FigmaStudentNew';

/** «طلاب الدورة» (D297) و«طلاب الحلقة» (D300): المسجَّلون الآن، ثم الإضافة، ثم العودة إلى صفحتها */
async function CircleStudentsPage({ circle, hifzPrograms, coursePrograms }: { circle: TeacherFormCircle } & Pick<Awaited<ReturnType<typeof loadTeacherFormOptions>>, 'hifzPrograms' | 'coursePrograms'>) {
  const course = circle.type === 'course';
  const where = course ? 'الدورة' : 'الحلقة';
  const { supabase } = await requireSession();
  const [{ data: rows }, { data: info }] = await checkedAll([
    supabase.from('enrollments').select('id, students(profiles!students_profile_id_fkey(full_name))').eq('circle_id', circle.id).eq('status', 'active'),
    supabase.from('circles').select('capacity').eq('id', circle.id).maybeSingle(),
  ]);
  const names = (rows ?? [])
    .map((r) => ({ id: r.id as string, name: (r.students as unknown as { profiles: { full_name: string } | null } | null)?.profiles?.full_name ?? '—' }))
    .sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  return (
    <>
      <PageHeader title={`طلاب ${where}`} subtitle={circle.name} actions={<Link href={`/${course ? 'courses' : 'circles'}/${circle.id}`} className={btnGhost}>صفحة {where}</Link>} />
      <div className="space-y-6">
        <Card title={`المسجَّلون في ${where}: ${names.length}${info?.capacity ? ` من ${info.capacity}` : ''}`}>
          {names.length ? (
            <ul className="grid gap-x-6 gap-y-1 text-sm font-bold text-navy sm:grid-cols-2 lg:grid-cols-3">
              {names.map((s) => <li key={s.id}>{s.name}</li>)}
            </ul>
          ) : (
            <p className="text-sm text-ink-muted">لم يُسجَّل أحد بعد. أضف الطلاب من الأسفل.</p>
          )}
        </Card>
        <CircleStudents circle={circle} hifzPrograms={hifzPrograms} coursePrograms={coursePrograms} />
      </div>
    </>
  );
}

/** إضافة طالب: صفحة كاملة بتصميم Figma (D76). في القالب الكلاسيكي تُستعمل النموذج داخل قائمة الطلاب. */
export default async function NewStudentPage({ searchParams }: { searchParams: Promise<{ circle?: string }> }) {
  const { circle: circleParam } = await searchParams;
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
    // D297، D300: الحلقة أو الدورة محددة من الرابط (أو هي الوحيدة) فتُفتح شاشتها مباشرة؛ ومن له أكثر من واحدة يختار أولاً
    const chosen = opts.circles.find((c) => c.id === circleParam) ?? (opts.circles.length === 1 ? opts.circles[0]! : null);
    if (circleParam && UUID_RE.test(circleParam) && !chosen) notFound();
    if (chosen) return <CircleStudentsPage circle={chosen} hifzPrograms={opts.hifzPrograms} coursePrograms={opts.coursePrograms} />;
    const { data: states } = await supabase.rpc('course_states');
    const finished = new Set(((states ?? []) as CourseState[]).filter((s) => s.state === 'finished').map((s) => s.circle_id));
    return (
      <>
        <PageHeader title="إضافة طلاب" subtitle="إلى أي حلقة أو دورة؟" />
        <ul className="grid gap-3 sm:grid-cols-2">
          {opts.circles.filter((c) => !finished.has(c.id)).map((c) => (
            <li key={c.id}>
              <Link href={`/students/new?circle=${c.id}`} className="flex items-center justify-between gap-3 rounded-2xl border border-line bg-white p-5 font-bold text-navy shadow-card hover:border-gold">
                {c.name} <KindTag type={c.type} />
              </Link>
            </li>
          ))}
        </ul>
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
