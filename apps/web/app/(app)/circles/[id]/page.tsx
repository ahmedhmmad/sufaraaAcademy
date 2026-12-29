import { circleLabel } from '@/lib/circle-label';
import { enforceCircleRoute } from '@/lib/server/circle-route';
import { ArchiveCircle } from './ArchiveCircle';
import { MoveCircle } from './MoveCircle';
import { CourseSheet } from './CourseSheet';
import { HifzSheet } from './HifzSheet';
import { MembershipNotes } from './MembershipNotes';
import { TransferRequestButton, type TransferTarget } from './TransferRequest';
import type { CircleExport } from '@/lib/reports/circle-export';
import { DeleteCircle } from './DeleteCircle';
import { CircleActivities } from './Activities';
import type { ActivityListItem } from '@/lib/activities';
import { CircleNoteForm } from './CircleNoteForm';
import { circleHref } from '@/lib/circle-href';
import { KindTag } from '@/components/CircleKind';
import { UUID_RE } from '@/lib/uuid';
import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, btnPrimary, Empty, Meter } from '@/components/ui';
import { EntityHero, Kpi, Section, TabBar } from '@/components/PageKit';
import { formatQuarters } from '@/lib/quarters';
import { DELIVERY_MODE, WEEKDAYS_ORDERED } from '@/lib/labels';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { AuditLink } from '@/components/AuditLink';
import { RenameCircle } from './RenameCircle';
import { RecordingModeSwitch } from './RecordingModeSwitch';
import { CirclePrograms } from './CirclePrograms';
import { CircleDetailsForm, CircleEditForm, CourseForm, CourseSurahSetting, type CircleRow, type CourseRow } from './CircleForms';
import { AssignTeacher, EnrollMany } from './Members';
import { EnrollmentStateBadge, EnrollmentStateButton } from '@/components/EnrollmentState';
import { BulkProgram } from './BulkProgram';
import { EndEnrollment, EndTeacher } from './Ends';
import { ScheduleForm, type SlotTimes } from './ScheduleForm';
import { StudentsSheet } from './StudentsSheet';
import { Graduates } from './Graduates';
import type { CircleGraduates } from '@/lib/course-states';
import { TableExport } from '@/components/TableExport';

interface Named {
  full_name: string;
  username: string | null;
}

const TABS = [
  ['students', 'الطلاب وتقدّمهم'],
  ['team', 'المعلمون والجدول'],
  ['info', 'بيانات الحلقة'],
  ['sheet', 'سجل المتابعة'],
  ['activities', 'الأنشطة والفعاليات'],
] as const;
type Tab = (typeof TABS)[number][0];

/** صفحة الحلقة (إعادة هيكلة بطلب المالك، spec/32): ترويسة بإجراء «أعمال اليوم»، وأربعة مؤشرات للشهر، وتبويبات. */
export default async function CirclePage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ tab?: string; m?: string }> }) {
  const { id } = await params;
  const { tab: tabParam, m: monthParam } = await searchParams;
  const tab: Tab = TABS.some(([k]) => k === tabParam) ? (tabParam as Tab) : 'students';
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();

  // الموجة الأولى (spec/89): كل ما يحتاج معرّف الحلقة وحده يُقرأ معاً، ومنه دالة التبويب الحالي.
  // القراءة بتوكن المستخدم (RLS)، فقراءة سجلات حلقة لا يراها ترجع فارغة كما قبل.
  const sheetMonth = /^\d{4}-\d{2}$/.test(monthParam ?? '') ? (monthParam as string) : new Date().toISOString().slice(0, 7);
  const monthStart = `${new Date().toISOString().slice(0, 7)}-01`;
  const [circleRes, teachersRes, courseRes, enrollmentsRes, slotsRes, { data: ach }, monthWorkRes, sheetRes, actsRes, gradRes] = await Promise.all([
    supabase.from('circles').select('*, centers(name)').eq('id', id).maybeSingle(),
    supabase.from('circle_teachers').select('user_id, kind, valid_from, profiles(full_name)').eq('circle_id', id).is('valid_to', null).order('kind'),
    supabase.from('courses').select('*').eq('circle_id', id).maybeSingle(),
    supabase
      .from('enrollments')
      .select('id, version, start_date, program, attendance_state, pause_reason, expected_return, state_since, students(id, profiles!students_profile_id_fkey(full_name, username))')
      .eq('circle_id', id)
      .eq('status', 'active')
      .order('start_date'),
    supabase.from('circle_schedule_slots').select('weekday, start_time, end_time').eq('circle_id', id).is('valid_to', null),
    supabase.rpc('circle_achievement', { p_circle: id }),
    supabase.from('student_work').select('student_id, kind, quarters').eq('circle_id', id).gte('work_date', monthStart).is('voided_at', null),
    tab === 'sheet' ? supabase.rpc('get_circle_month_export', { p_circle: id, p_period: `${sheetMonth}-01` }) : null,
    tab === 'activities' ? supabase.rpc('list_activities', { p_circle: id }) : null,
    supabase.rpc('circle_graduates', { p_circle: id }),
  ]);
  if (circleRes.error) throw circleRes.error;
  const circle = circleRes.data;
  if (!circle) notFound();
  // المحذوفة حذفاً ناعماً (spec/94) لا يراها إلا مدير النظام
  const deletedAt = (circle.deleted_at as string | null) ?? null;
  if (deletedAt && !me.global_roles.includes('admin')) notFound();
  await enforceCircleRoute(circle.type);
  const [{ data: teachers }, { data: course }, { data: enrollments }, { data: slots }, { data: monthWork }] = await checkedAll([teachersRes, courseRes, enrollmentsRes, slotsRes, monthWorkRes]);

  const centerId = circle.center_id as string;
  const weekdays = (slots ?? []).map((s) => s.weekday as number);
  const slotTimes: SlotTimes = Object.fromEntries((slots ?? []).map((s) => [s.weekday as number, { start: ((s.start_time as string | null) ?? '').slice(0, 5), end: ((s.end_time as string | null) ?? '').slice(0, 5) }]));
  const achievement = ach as { sessions: number; attendance_rate: number | null; actual_pages: number; expected_pages: number | null; indicator: number | null; basis: string | null } | null;
  const canWork = can(me, 'recitation.write', centerId) || me.memberships.some((m) => m.role === 'teacher' && m.center_id === centerId);
  const manage = can(me, 'circles.manage', centerId);
  const canEnroll = can(me, 'enrollments.manage', centerId);
  // D243: المعلم لحلقته (والقاعدة تتحقق من الحلقة)، والمشرف ومدير المركز
  // صلاحية المعلم نطاقها «الحلقة» فلا تظهر في effective_permissions (عامة ومركز فقط): معلم الحلقة صراحةً
  const canState = can(me, 'enrollments.state', centerId) || (teachers ?? []).some((t) => t.user_id === me.profile.id);
  const STATE_ORDER: Record<string, number> = { regular: 0, paused: 1, lapsed: 2 };
  // نقل المعلم طالبه داخل المركز (D130، D300): فوري بلا موافقة
  const canRequestTransfer = !canEnroll && (teachers ?? []).some((t) => t.user_id === me.profile.id);
  const studentIds = (enrollments ?? []).map((e) => (e.students as unknown as { id: string } | null)?.id).filter(Boolean) as string[];

  // الموجة الثانية: ما يعتمد على مركز الحلقة أو معلميها أو طلابها، معاً.
  // سجلات الحلقة لقرار الحذف (D113، D115): تُحسب لمن يديرها فقط
  const headCount = (table: string) => supabase.from(table).select('*', { count: 'exact', head: true }).eq('circle_id', id);
  const none = <T,>(data: T) => Promise.resolve({ data, error: null, count: 0 });
  const [{ data: targetRaw }, { data: pendingRows }, centerTeachersRes, centerStudentsRes, hifzNowRes, progRes, ...counts] = await Promise.all([
    // الوجهات بدالة في الخادم: المعلم لا يرى حلقات غيره بقراءة الجدول
    canRequestTransfer ? supabase.rpc('transfer_targets', { p_circle: id }) : none(null),
    canRequestTransfer ? supabase.from('transfer_requests').select('from_enrollment_id').eq('from_circle_id', id).eq('status', 'pending') : none([] as { from_enrollment_id: string }[]),
    // خيارات الإسناد والتسجيل (تظهر لمن يملك الصلاحية فقط)
    manage
      ? supabase.from('center_memberships').select('user_id, profiles(full_name)').eq('center_id', centerId).eq('role', 'teacher').eq('active', true)
      : none([] as { user_id: string; profiles: unknown }[]),
    canEnroll
      ? supabase.from('students').select('id, profiles!students_profile_id_fkey(full_name)').eq('home_center_id', centerId).eq('status', 'active')
      : none([] as { id: string; profiles: unknown }[]),
    // D300: حلقة كل طالب الحالية في المركز، فتسجيله هنا ينقله منها
    canEnroll && circle.type === 'hifz'
      ? supabase.from('enrollments').select('student_id, circles!inner(name, type)').eq('center_id', centerId).eq('status', 'active').eq('circles.type', 'hifz').neq('circle_id', id)
      : none([] as { student_id: string; circles: unknown }[]),
    studentIds.length ? supabase.from('student_progress').select('student_id, current_juz').in('student_id', studentIds) : none([] as { student_id: string; current_juz: number }[]),
    ...(manage ? ['student_attendance', 'student_work', 'monthly_reports', 'exams', 'weekly_attendance'].map(headCount) : []),
  ]);
  const [{ data: centerTeachers }, { data: centerStudents }, { data: hifzNow }, { data: prog }] = await checkedAll([centerTeachersRes, centerStudentsRes, hifzNowRes, progRes]);
  const [attendance = 0, work = 0, reports = 0, exams = 0, weekly = 0] = counts.map((c) => c.count ?? 0);
  const records = { attendance: attendance + weekly, work, reports, exams };
  const targetRows = (targetRaw as { id: string; name: string; type: string; programs: string[] | null; sub_code: string | null; group_note: string | null }[] | null) ?? [];
  const transferTargets: TransferTarget[] = targetRows.map((c) => ({
    id: c.id as string,
    name: circleLabel([c.name, c.sub_code].filter(Boolean).join(' '), c.group_note),
    type: c.type as 'hifz' | 'course',
    programs: (c.programs as string[] | null) ?? [],
  }));
  const pendingTransfer = new Set((pendingRows ?? []).map((r) => r.from_enrollment_id as string));

  const assigned = new Set((teachers ?? []).map((t) => t.user_id));
  const teacherOptions = (centerTeachers ?? [])
    .filter((t) => !assigned.has(t.user_id))
    .map((t) => ({ user_id: t.user_id, name: (t.profiles as unknown as { full_name: string } | null)?.full_name ?? '—' }));
  const enrolledStudents = new Set((enrollments ?? []).map((e) => (e.students as unknown as { id: string } | null)?.id));
  const hifzOf = new Map((hifzNow ?? []).map((e) => [e.student_id as string, (e.circles as unknown as { name: string } | null)?.name ?? '']));
  const studentOptions = (centerStudents ?? [])
    .filter((s) => !enrolledStudents.has(s.id))
        .map((s) => ({ id: s.id, name: (s.profiles as unknown as { full_name: string } | null)?.full_name ?? '—', hint: hifzOf.has(s.id) ? `في حلقة: ${hifzOf.get(s.id)}` : undefined }));

  const row = circle as unknown as CircleRow & { centers: { name: string } | null };
  const mainTeacher = (teachers ?? []).find((t) => t.kind === 'main');
  const mainTeacherName = (mainTeacher?.profiles as unknown as { full_name: string } | null)?.full_name ?? null;

  // تقدّم كل طالب هذا الشهر في هذه الحلقة، وجزؤه الحالي
  const per = new Map<string, { n: number; r: number }>();
  for (const w of monthWork ?? []) {
    const x = per.get(w.student_id) ?? { n: 0, r: 0 };
    if (w.kind === 'new_memorization') x.n += w.quarters;
    else if (w.kind === 'review') x.r += w.quarters;
    per.set(w.student_id, x);
  }
  const juzOf = new Map((prog ?? []).map((p) => [p.student_id as string, p.current_juz as number]));
  const totalNew = [...per.values()].reduce((s, x) => s + x.n, 0);
  const totalReview = [...per.values()].reduce((s, x) => s + x.r, 0);
  const month = new Date().toLocaleDateString('ar-EG', { month: 'long', year: 'numeric' });
  const days = WEEKDAYS_ORDERED.filter(([iso]) => weekdays.includes(iso));
  // في سطر عربي: «من 16:00 إلى 18:00» لا «16:00–18:00» (CLAUDE.md)
  const timeLine = days.filter(([iso]) => slotTimes[iso]?.start).map(([iso, l]) => `${l} من ${slotTimes[iso]!.start} إلى ${slotTimes[iso]!.end}`).join(' · ');
  const count = enrollments?.length ?? 0;
  // الدورة المنتهية وخريجوها (spec/123)
  if (gradRes.error) throw gradRes.error;
  const graduates = gradRes.data as CircleGraduates | null;
  const finished = graduates?.state?.state === 'finished' ? graduates.state : null;
  const gradRows = graduates?.rows ?? [];
  const isAdmin = me.global_roles.includes('admin');
  // D297، D300: المعلم يضيف الطلاب من صفحة حلقته أو دورته؛ والمشرف له «تسجيل طلاب» هنا
  const canAdd = circle.active === true && !finished && canRequestTransfer;

  const archivedAt = (circle.archived_at as string | null) ?? null;
  return (
    <div className="space-y-6">
      {deletedAt ? (
        <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-bad-bd bg-bad-bg p-4">
          <b className="text-bad-fg">{circle.type === 'course' ? 'هذه الدورة محذوفة' : 'هذه الحلقة محذوفة'} منذ {deletedAt.slice(0, 10)}</b>
          <span className="text-sm text-ink-muted">سجلاتها محفوظة. تُستعاد أو تُحذف نهائياً من المحذوفات.</span>
          <Link href="/circles/deleted" className="ms-auto font-bold text-gold-700 underline">
            المحذوفات
          </Link>
        </div>
      ) : archivedAt ? (
        <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-gold bg-gold-soft p-4">
          <b className="text-navy">{circle.type === 'course' ? 'هذه الدورة مؤرشفة' : 'هذه الحلقة مؤرشفة'} منذ {archivedAt.slice(0, 10)}</b>
          <span className="text-sm text-ink-muted">لا تظهر في القوائم والكشوف والتقارير، وطلابها وتقدمهم محفوظون.</span>
          {manage ? <div className="ms-auto"><ArchiveCircle circleId={id} name={circle.name as string} isCourse={circle.type === 'course'} archived /></div> : null}
        </div>
      ) : null}
      {finished ? (
        <div className="flex flex-wrap items-center gap-x-4 gap-y-2 rounded-2xl border-2 border-gold bg-gold-soft p-4">
          <b className="text-lg text-navy">هذه الدورة منتهية</b>
          <span className="text-sm font-bold text-navy">
            {finished.exam_date ? `الاختبار النهائي: ${finished.exam_date} · ` : ''}الخريجون: {finished.graduates}{count ? ` · ما زال مسجَّلاً: ${count}` : ''}
          </span>
          {course ? <Link href={circleHref(circle, '/evaluation')} className="ms-auto font-bold text-gold-700 underline">النتائج</Link> : null}
        </div>
      ) : null}
      <EntityHero
        back={{ href: `/centers/${centerId}?tab=${circle.type === 'course' ? 'courses' : 'hifz'}`, label: row.centers?.name ?? 'المركز' }}
        title={circleLabel(row.name, circle.group_note as string | null)}
        meta={
          <>
            <KindTag type={row.type} />
            {circle.sub_code ? <span className="font-bold text-gold-300">{circle.sub_code}</span> : null}
            <span>المحفّظ: {mainTeacherName ?? <span className="text-gold-300">لم يُعيَّن</span>}</span>
            {days.length ? <span>{days.map(([, l]) => l).join('، ')}</span> : <span className="text-gold-300">لم يُحدَّد جدول</span>}
            {circle.location ? <span>{circle.location}</span> : null}
            {circle.recording_mode === 'weekly' ? <span className="font-bold text-gold-300">رصد أسبوعي</span> : null}
          </>
        }
        badges={
          <>
            {finished ? <Badge tone="gold">منتهية</Badge> : null}
            {DELIVERY_MODE[circle.delivery_mode] ? <Badge tone={DELIVERY_MODE[circle.delivery_mode]!.tone}>{DELIVERY_MODE[circle.delivery_mode]!.label}</Badge> : null}
          </>
        }
        actions={
          <div className="flex flex-wrap gap-2">
            {canWork && !(finished && !count) ? (
              <Link href={circleHref(circle, '/day')} className="inline-flex h-11 items-center gap-2 rounded-xl border border-gold/40 bg-gold-gradient px-5 text-sm font-bold text-navy-900">
                {circle.recording_mode === 'weekly' ? 'رصد الأسبوع' : 'أعمال اليوم'}
              </Link>
            ) : null}
            {manage ? <RenameCircle circleId={id} name={row.name} version={circle.version} label={circle.type === 'course' ? 'تعديل اسم الدورة' : 'تعديل اسم الحلقة'} /> : null}
            {circle.type === 'course' && course ? (
              <Link href={circleHref(circle, '/evaluation')} className="inline-flex h-11 items-center rounded-xl border border-white/30 bg-white/10 px-4 text-sm font-bold text-white">
                التقييم والنتائج
              </Link>
            ) : null}
            {can(me, 'circles.recording_mode', centerId) ? <RecordingModeSwitch circleId={id} mode={(circle.recording_mode as string) ?? 'daily'} /> : null}
            <AuditLink subject={id} show={can(me, 'audit.read')} />
          </div>
        }
      />

      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        {finished ? (
          <Kpi label="الخريجون" value={finished.graduates} unit="طالب" hint={count ? `ما زال مسجَّلاً: ${count}` : 'لم يبقَ مسجَّلون'} icon="students" accent="navy" />
        ) : (
        <Kpi label="الطلاب" value={count} unit={row.capacity ? `من ${row.capacity}` : 'طالب'} hint={row.capacity ? `${Math.max(0, row.capacity - count)} مقعداً متاحاً` : 'بلا سعة محددة'} icon="students" accent="navy" />
        )}
        <Kpi label={`الحفظ الجديد · ${month}`} value={formatQuarters(totalNew)} hint={`${per.size} من ${count} سُجّلت لهم أعمال هذا الشهر`} icon="book" accent="gold" />
        <Kpi label={`المراجعة · ${month}`} value={formatQuarters(totalReview)} hint="مجموع مراجعة الطلاب هذا الشهر" icon="check" accent="green" />
        <Kpi
          label="مؤشر الإنجاز"
          value={achievement?.indicator == null ? '—' : `${achievement.indicator}%`}
          hint={achievement?.indicator == null ? 'لا بيانات بعد' : achievement.basis === 'plan' ? `محفوظ ${achievement.actual_pages} من ${achievement.expected_pages} صفحة متوقعة` : 'نسبة الحضور (لا خطة رقمية)'}
          icon="chart"
          accent="info"
        >
          <div className="mt-3">
            <Meter value={achievement?.indicator ?? 0} label="مؤشر الإنجاز" />
          </div>
        </Kpi>
      </div>

      <TabBar base={circleHref(circle)} tabs={TABS} current={tab} label="أقسام الحلقة" />

      {tab === 'sheet' && sheetRes ? (() => {
        // سجل المتابعة (D122، وللتحفيظ بطلب المالك 2026-11-19): الشهر من ?m= وإلا الشهر الحالي (يُقرأ في الموجة الأولى)
        const { data: sheet, error: sheetErr } = sheetRes;
        if (sheetErr || !sheet) return <Empty>لا يمكن عرض سجل المتابعة: {sheetErr?.message ?? 'لا بيانات'}</Empty>;
        return (
          <>
            {circle.type !== 'course' ? (
              <HifzSheet d={sheet as CircleExport} circleId={id} month={sheetMonth} />
            ) : (
              <CourseSheet d={sheet as CircleExport} circleId={id} month={sheetMonth} editable={manage || can(me, 'recitation.write', centerId)} />
            )}
            <MembershipNotes d={sheet as CircleExport} />
          </>
        );
      })() : null}

      {tab === 'activities' && actsRes ? (() => {
        const { data: acts, error: actsErr } = actsRes;
        if (actsErr) return <Empty>تعذّر عرض الفعاليات: {actsErr.message}</Empty>;
        const mine = (teachers ?? []).some((t) => t.user_id === me.profile.id);
        return (
          <CircleActivities
            circleId={id}
            items={(acts ?? []) as ActivityListItem[]}
            canPropose={mine || can(me, 'activities.propose', centerId)}
            today={new Date().toISOString().slice(0, 10)}
          />
        );
      })() : null}

      {tab === 'students' && finished && gradRows.length ? <Graduates rows={gradRows} isCourse /> : null}

      {tab === 'students' ? (
        <Section title={finished ? 'ما زال مسجَّلاً في الدورة' : 'طلاب الحلقة'} subtitle={`تقدّم كل طالب في ${month}، وجزؤه الحالي`}>
          {canEnroll ? (
            <details className="rounded-2xl border border-line bg-white p-4 shadow-card">
              <summary className="cursor-pointer text-sm font-bold text-navy">تسجيل طلاب في الحلقة</summary>
              <div className="mt-3">
                <EnrollMany circleId={id} students={studentOptions} capacityLeft={row.capacity ? Math.max(0, row.capacity - count) : null} programs={circle.type === 'hifz' ? ((circle.programs as string[] | null) ?? ['hifz']) : []} />
              </div>
            </details>
          ) : null}
          {canAdd ? (
            <Link href={`/students/new?circle=${id}`} className={btnPrimary}>{circle.type === 'course' ? 'إضافة طلاب الدورة' : 'إضافة طلاب الحلقة'}</Link>
          ) : null}
          {canEnroll && circle.type === 'hifz' && count ? (
            <details className="rounded-2xl border border-line bg-white p-4 shadow-card">
              <summary className="cursor-pointer text-sm font-bold text-navy">تغيير برنامج الطلاب دفعة واحدة</summary>
              <div className="mt-3">
                <BulkProgram
                  circleId={id}
                  programs={(circle.programs as string[] | null) ?? ['hifz']}
                  rows={enrollments!.map((e) => ({ enrollmentId: e.id, name: (e.students as unknown as { profiles: Named | null } | null)?.profiles?.full_name ?? '—', program: (e.program as string | null) ?? null }))}
                />
              </div>
            </details>
          ) : null}
          {count ? (
            <div className="overflow-x-auto rounded-2xl border border-line bg-white shadow-card">
              <table className="w-full min-w-[40rem] text-sm">
                <thead className="bg-navy-50 text-navy">
                  <tr>
                    {['الطالب', 'الجزء الحالي', 'حفظ الشهر', 'مراجعة الشهر', 'منذ', ''].map((h) => (
                      <th key={h} className="px-4 py-3 text-start text-xs font-extrabold">{h}</th>
                    ))}
                  </tr>
                </thead>
                <tbody className="divide-y divide-line">
                  {[...enrollments!].sort((a, b) => (STATE_ORDER[a.attendance_state ?? 'regular'] ?? 0) - (STATE_ORDER[b.attendance_state ?? 'regular'] ?? 0)).map((e) => {
                    const s = e.students as unknown as { id: string; profiles: Named | null } | null;
                    const x = s ? per.get(s.id) : undefined;
                    return (
                      <tr key={e.id} className="hover:bg-paper">
                        <td className="px-4 py-3 text-start">
                          {s ? <Link href={`/students/${s.id}`} className="font-bold text-navy hover:underline">{s.profiles?.full_name}</Link> : '—'}{' '}
                          <EnrollmentStateBadge s={e} />
                        </td>
                        <td className="px-4 py-3 text-start tabular-nums">{s && juzOf.get(s.id) ? `الجزء ${juzOf.get(s.id)}` : '—'}</td>
                        <td className="px-4 py-3 text-start font-bold tabular-nums text-gold-700">{x?.n ? formatQuarters(x.n) : '—'}</td>
                        <td className="px-4 py-3 text-start font-bold tabular-nums text-ok-fg">{x?.r ? formatQuarters(x.r) : '—'}</td>
                        <td className="px-4 py-3 text-start tabular-nums text-ink-muted">{e.start_date}</td>
                        <td className="px-4 py-3 text-start">{canState ? <EnrollmentStateButton enrollmentId={e.id} current={e} studentName={s?.profiles?.full_name} /> : null}{canEnroll ? <EndEnrollment enrollmentId={e.id} version={e.version} /> : canRequestTransfer && s ? <TransferRequestButton enrollmentId={e.id} studentName={s.profiles?.full_name ?? ''} targets={transferTargets} pending={pendingTransfer.has(e.id)} /> : null}</td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          ) : (
            <Empty>{finished ? 'لم يبقَ في الدورة مسجَّلون.' : 'لا طلاب مسجلون.'}</Empty>
          )}
        </Section>
      ) : null}

      {tab === 'students' && !finished && gradRows.length ? <Graduates rows={gradRows} isCourse={circle.type === 'course'} /> : null}

      {/* كشف بيانات طلاب الحلقة (D194، spec/82): لكل من يقرأ تقاريرها؛ والصلاحية في القاعدة */}
      {tab === 'students' && enrollments?.length && ((teachers ?? []).some((t) => t.user_id === me.profile.id) || can(me, 'reports.export', centerId)) ? (
        <Section title="كشف بيانات الطلاب" subtitle="الاسم والبرنامج والهوية والميلاد وولي الأمر والأجزاء والالتحاق والاتجاه وآخر سورة وخطة الشهر والدورات">
          <TableExport report="students-roster" params={{ circle: id }} />
        </Section>
      ) : null}

      {/* ملف بيانات الطلاب الشامل (D173، spec/71 م-2): لمن يعدّل طلاب الحلقة؛ والصلاحية لكل صف في القاعدة */}
      {tab === 'students' && enrollments?.length && ((teachers ?? []).some((t) => t.user_id === me.profile.id) || can(me, 'students.edit', centerId)) ? (
        <Section title="ملف بيانات الطلاب" subtitle="تصحيح البيانات والاتجاه وآخر موضع لكل الطلاب دفعة واحدة من Excel">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <StudentsSheet circleId={id} />
          </div>
        </Section>
      ) : null}

      {tab === 'team' ? (
        <div className="grid gap-6 lg:grid-cols-2">
          <Section title="المعلمون">
            <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
              {teachers?.length ? (
                <ul className="divide-y divide-line text-sm">
                  {teachers.map((t) => (
                    <li key={t.user_id} className="flex items-center justify-between gap-2 py-2.5">
                      <span className="flex items-center gap-2">
                        <Link href={`/staff/${t.user_id}`} className="font-bold text-navy hover:underline">{(t.profiles as unknown as { full_name: string } | null)?.full_name}</Link>
                        <Badge tone={t.kind === 'main' ? 'gold' : 'gray'}>{t.kind === 'main' ? 'رئيسي' : 'مساعد'}</Badge>
                      </span>
                      {manage ? <EndTeacher circleId={id} userId={t.user_id} /> : null}
                    </li>
                  ))}
                </ul>
              ) : (
                <p className="text-sm text-ink-muted">لم يُعيَّن معلم بعد.</p>
              )}
              {manage ? (
                <div className="mt-4 border-t border-line pt-4">
                  <AssignTeacher circleId={id} teachers={teacherOptions.map((t) => ({ id: t.user_id, name: t.name }))} />
                </div>
              ) : null}
            </div>
          </Section>
          <Section title="جدول الحلقة" subtitle={timeLine || undefined}>
            <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
              {manage ? (
                <ScheduleForm circleId={id} weekdays={weekdays} times={slotTimes} />
              ) : days.length ? (
                <p className="text-sm font-bold text-navy">{days.map(([, l]) => l).join('، ')}</p>
              ) : (
                <p className="text-sm text-ink-muted">لم يُحدَّد جدول بعد.</p>
              )}
            </div>
          </Section>
        </div>
      ) : null}

      {tab === 'info' ? (
        <div className="space-y-6">
          <Section title="ملف الحلقة">
            <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
              <dl className="grid gap-x-8 gap-y-3 text-sm md:grid-cols-2">
                {(
                  [
                    ['المركز', row.centers?.name],
                    ['نوع الحلقة', DELIVERY_MODE[circle.delivery_mode]?.label],
                    ['المكان', circle.location],
                    ['الفئة العمرية', circle.age_group],
                    ['المنهج', circle.curriculum],
                    ['تاريخ البداية', circle.start_date],
                    ['المواعيد', timeLine || null],
                    ['المشرف', circle.supervisor_name],
                    [
                      'خطة الحلقة',
                      circle.plan_pages_per_day
                        ? `${circle.plan_pages_per_day} صفحة يومياً لكل طالب`
                        : circle.plan_juz_target
                          ? `${circle.plan_juz_target} جزءاً${circle.plan_end_date ? ` حتى ${circle.plan_end_date}` : ''}`
                          : null,
                    ],
                  ] as [string, string | null | undefined][]
                ).map(([k, v]) => (
                  <div key={k} className="flex flex-wrap gap-x-2">
                    <dt className="font-bold text-gold-700">{k} :</dt>
                    <dd className="font-bold text-navy">{v || <span className="font-normal text-ink-muted">—</span>}</dd>
                  </div>
                ))}
                {circle.group_link || circle.meeting_link ? (
                  <div className="flex flex-wrap gap-x-2 md:col-span-2">
                    <dt className="font-bold text-gold-700">الروابط :</dt>
                    <dd dir="ltr" className="flex min-w-0 flex-wrap gap-3">
                      {[circle.group_link, circle.meeting_link].filter(Boolean).map((l) => (
                        <a key={l as string} href={l as string} target="_blank" rel="noreferrer noopener" className="truncate font-bold text-navy hover:underline">{l as string}</a>
                      ))}
                    </dd>
                  </div>
                ) : null}
              </dl>
            </div>
          </Section>

          {circle.type === 'hifz' ? <MoveCircle circleId={id} name={row.name} /> : null}

          {manage && !deletedAt ? (
            <details id="edit" className="rounded-2xl border border-line bg-white p-5 shadow-card">
              <summary className="cursor-pointer text-sm font-bold text-navy">تعديل بيانات الحلقة وتفاصيل انعقادها</summary>
              <div className="mt-4 space-y-6">
                {circle.type === 'hifz' ? <CirclePrograms circleId={id} programs={(circle.programs as string[] | null) ?? ['hifz']} defaultProgram={(circle.default_program as string | null) ?? null} /> : null}
                <CircleEditForm circle={row} />
                {circle.type === 'course' ? <CircleNoteForm circleId={id} note={(circle.group_note as string | null) ?? null} subCode={(circle.sub_code as string | null) ?? null} /> : null}
                {circle.type === 'course' ? <CourseSurahSetting circleId={id} value={(circle.has_current_surah as boolean | null) ?? null} /> : null}
                <CircleDetailsForm circle={circle as never} />
                {archivedAt ? null : <ArchiveCircle circleId={id} name={row.name} isCourse={circle.type === 'course'} archived={false} />}
                <DeleteCircle circleId={id} name={row.name} isCourse={circle.type === 'course'} activeStudents={count} records={records} isAdmin={isAdmin} base={circleHref(circle)} />
              </div>
            </details>
          ) : null}

          {row.type === 'course' ? (
            <Section title="الدورة">
              <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
                {manage || can(me, 'courses.manage', centerId) ? (
                  <CourseForm circleId={id} course={course as CourseRow | null} />
                ) : course ? (
                  <p className="text-sm">{course.title}</p>
                ) : (
                  <Empty>لم تُنشأ دورة بعد.</Empty>
                )}
              </div>
            </Section>
          ) : null}
        </div>
      ) : null}
    </div>
  );
}
