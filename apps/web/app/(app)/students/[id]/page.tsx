import { weekStatusText } from '@/lib/course-week';
import { circleLabel, circleName } from '@/lib/circle-label';
import { KindTag, kindStripe } from '@/components/CircleKind';
import { QuranMap, type QuranMapData } from '@/components/QuranMap';
import { circleHref } from '@/lib/circle-href';
import { UUID_RE } from '@/lib/uuid';
import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { EndEnrollment } from '@/app/(app)/circles/[id]/Ends';
import { Badge, Card, Empty, Meter, Table, td } from '@/components/ui';
import { AHKAM, CURRICULUM, DELIVERY, GENDER, GUARDIAN_RELATION, STUDENT_STATUS } from '@/lib/labels';
import { can, isAttendanceManager, screenHidden } from '@/lib/me';
import { StudentCards, TeacherStudentHero } from './StudentCards';
import { formatQuarters } from '@/lib/quarters';
import { formatRange } from '@/lib/quran';
import { readNationalId } from '@/lib/server/national-id';
import { requireSession } from '@/lib/server/session';
import { AuditLink } from '@/components/AuditLink';
import { MonthBar, monthOf } from '@/app/(app)/attendance/parts';
import { type AttendanceSummary, type ProgressData } from './ProgressSummary';
import { AccountActions } from '@/components/AccountActions';
import { StudentErase } from './StudentErase';
import { ChangeUsername } from '@/components/ChangeUsername';
import { TransferStudentCenter, TransferStudentCircle } from '@/components/TransferForms';
import { StudentDetailsCard, type StudentDetailsData } from './StudentDetails';
import { getTemplate } from '@/lib/server/template';
import { EntityHero, Kpi, Section, TabBar } from '@/components/PageKit';
import { programLabel, StudentPrograms, type ProgramsHistory } from './StudentPrograms';
import { TransferRequests, type TransferRequestRow } from '../../circles/[id]/TransferRequest';
import type { GuardianMonthlyState } from './GuardianMonthly';
import { EnrollInCircle, EnrollmentProgram, GuardianCreate, SetPrimaryGuardian, StatusForm, UnlinkGuardian } from './StudentForms';
import { EnrollmentStateBadge, EnrollmentStateButton } from '@/components/EnrollmentState';

const STATE_SOURCE: Record<string, string> = { manual: 'يدوي', auto: 'تلقائي', attendance: 'بالحضور', monthly_end: 'إنهاء شهري', exam: 'بالاختبار' };

const WORK_KIND: Record<string, { label: string; tone: 'green' | 'navy' | 'gold' }> = {
  new_memorization: { label: 'حفظ جديد', tone: 'gold' },
  review: { label: 'مراجعة', tone: 'navy' },
  new_assignment: { label: 'واجب', tone: 'green' },
};

const ATT: Record<string, { label: string; tone: 'green' | 'gold' | 'red' | 'gray' }> = {
  present: { label: 'حاضر', tone: 'green' },
  absent: { label: 'غائب', tone: 'red' },
};


/** رقم الهوية كاملاً لمن يحق له (D82): مشفر خارج القاعدة، فيُفك في الخادم. إن تعذّر (مفتاح غير مضبوط) يبقى المقنَّع. */
async function withFullNationalId<T extends { national_id: string | null; pii?: boolean; national_id_encrypted?: boolean }>(
  supabase: Parameters<typeof readNationalId>[0],
  actorId: string,
  personId: string,
  d: T | null,
): Promise<T | null> {
  if (!d || !d.pii || !d.national_id_encrypted) return d;
  try {
    return { ...d, national_id: await readNationalId(supabase, actorId, personId) };
  } catch (e) {
    console.error('[national-id] تعذّر فك رقم الهوية', e instanceof Error ? e.message : e);
    return d;
  }
}

const TABS = [
  ['progress', 'الحفظ والتقدم'],
  ['attendance', 'الحضور'],
  ['exams', 'الاختبارات'],
  ['info', 'البيانات والحساب'],
] as const;
type Tab = (typeof TABS)[number][0];

/** صفحة الطالب (إعادة هيكلة بطلب المالك، spec/32): ترويسة، وتنبيه الاستحقاق، وأربعة مؤشرات، ثم تبويبات بغرض واحد لكل منها. */
export default async function StudentPage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ m?: string; tab?: string }> }) {
  const { id } = await params;
  const sp = await searchParams;
  const attMonth = monthOf(sp.m);
  const tab: Tab = TABS.some(([k]) => k === sp.tab) ? (sp.tab as Tab) : sp.m ? 'attendance' : 'progress';
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me, user } = await requireSession();

  const { data: student } = await supabase
    .from('students')
    .select('*, centers(name), profiles!students_profile_id_fkey(id, full_name, username, gender, birth_date, active, pseudonymized_at)')
    .eq('id', id)
    .maybeSingle()
    .throwOnError();
  if (!student) notFound();

  const centerId = student.home_center_id as string;
  const profile = student.profiles as unknown as { id: string; full_name: string; username: string | null; gender: string | null; birth_date: string | null; active: boolean; pseudonymized_at: string | null };
  // الطالب الممسوح بطلبه (spec/94) لم تعد له صفحة: يبقى منه بديل بلا اسم لشهاداته أو مكافآته فقط
  if (profile.pseudonymized_at) notFound();

  // نتائج الاختبارات المعتمدة فقط (الطاقم يرى المرصود قبل الاعتماد في صفحة الاختبار)
  const { data: exRows } = await supabase
    .from('exam_results')
    .select('exam_id, total, grade, passed, exams!inner(title, status, approved_at)')
    .eq('student_id', id)
    .eq('exams.status', 'approved');
  const examResults = (exRows ?? [])
    .map((r) => {
      const ex = r.exams as unknown as { title: string; approved_at: string | null };
      return { exam_id: r.exam_id as string, total: r.total, grade: r.grade, passed: r.passed, title: ex.title, approved_at: ex.approved_at };
    })
    .sort((a, b) => (b.approved_at ?? '').localeCompare(a.approved_at ?? ''));
  // spec/32 ب-3 (D98): سطر الطالب في التقارير الشهرية (السياسة تحصرها في طاقم الحلقة والمركز)
  const { data: mrRows } = await supabase
    .from('monthly_report_rows')
    .select('report_id, new_quarters, review_quarters, attendance_days, teacher_notes, monthly_reports!inner(period, status, circles(name, group_note))')
    .eq('student_id', id);
  const monthly = (mrRows ?? [])
    .map((r) => {
      const m = r.monthly_reports as unknown as { period: string; status: string; circles: { name: string } | null };
      return { id: r.report_id as string, period: m.period, status: m.status, circle: m.circles ? circleName(m.circles) : '', newQ: r.new_quarters as number, reviewQ: r.review_quarters as number, notes: r.teacher_notes as string | null };
    })
    .sort((a, b) => b.period.localeCompare(a.period));
  // البرامج وسجلها وتقدّمها (D128)
  const { data: progHist } = await supabase.rpc('student_programs_history', { p_student: id });
  const programs = (progHist as ProgramsHistory | null) ?? { enrollments: [], periods: [], changes: [], progress: [] };
  const programOf = new Map(programs.enrollments.map((e) => [e.id, programLabel(e)]));
  const programToday = new Map(programs.enrollments.map((e) => [e.id, e.today]));
  const canManageEnroll = can(me, 'enrollments.manage', centerId);
  // طلبات النقل (D130): المشرف يعتمد أو يرفض هنا
  const { data: trRaw } = await supabase.rpc('student_transfer_requests', { p_student: id });
  const transfers = (trRaw as TransferRequestRow[] | null) ?? [];
  // D243: سجل حالة التسجيل (آخر 20 تغييراً)
  const { data: stateLog } = await supabase
    .from('enrollment_state_log')
    .select('id, enrollment_id, from_state, to_state, source, reason, changed_at, circles(name)')
    .eq('student_id', id)
    .order('changed_at', { ascending: false })
    .limit(20);
  // spec/105: سجل اختبارات برامج التحفيظ
  const { data: examsRaw } = await supabase.rpc('list_program_exams', { p_student: id });
  const programExams = (examsRaw as { id: string; program_name: string; mark: number; pass_mark: number; passed: boolean; exam_date: string; next_program_name: string | null; notes: string | null; recorded_by_name: string | null }[] | null) ?? [];
  const [{ data: enrollments }, { data: guardians }, { data: openCircles }, { data: recentWork }] = await checkedAll([
    supabase
      .from('enrollments')
      .select('id, center_id, status, version, start_date, end_date, program, attendance_state, pause_reason, expected_return, state_since, circles(id, name, type, programs, sub_code, group_note, centers(name), circle_teachers(kind, valid_to, profiles(full_name)))')
      .eq('student_id', id)
      .order('start_date', { ascending: false }),
    supabase.from('guardian_students').select('guardian_id, relation, is_primary, profiles(full_name, phone)').eq('student_id', id),
    can(me, 'enrollments.manage', centerId)
      ? supabase.from('circles').select('id, name, type, capacity, programs, default_program, circle_teachers(kind, valid_to, profiles(full_name)), enrollments(status)').eq('center_id', centerId).eq('active', true).order('name')
      : Promise.resolve({ data: [] as { id: string; name: string; type: string; capacity: number | null; programs: string[]; default_program: string | null; circle_teachers: unknown; enrollments: unknown }[] }),
    supabase
      .from('student_work')
      .select('id, work_date, kind, quarters, note, start_idx, end_idx, circles(name, group_note)')
      .eq('student_id', id)
      .is('voided_at', null)
      .order('work_date', { ascending: false })
      .order('entered_at', { ascending: false })
      .limit(12),
  ]);

  const activeIds = new Set((enrollments ?? []).filter((e) => e.status === 'active').map((e) => (e.circles as unknown as { id: string } | null)?.id));
  const circleOptions = (openCircles ?? [])
    .filter((c) => !activeIds.has(c.id))
    .map((c) => ({
      id: c.id,
      name: c.name,
      type: c.type,
      capacity: c.capacity,
      programs: (c.programs as string[] | null) ?? [],
      default_program: (c.default_program as string | null) ?? null,
      teacher: ((c.circle_teachers as { kind: string; valid_to: string | null; profiles: { full_name: string } | null }[] | null) ?? []).find((t) => t.kind === 'main' && !t.valid_to)?.profiles?.full_name ?? null,
      enrolled: ((c.enrollments as { status: string }[] | null) ?? []).filter((e) => e.status === 'active').length,
    }));
  const canCross = can(me, 'enrollments.cross_center') && can(me, 'students.manage', centerId);
  const { data: otherCenters } = canCross ? await supabase.from('centers').select('id, name').eq('active', true).neq('id', centerId).order('name') : { data: [] as { id: string; name: string }[] };
  const activeEnrollOpts = (enrollments ?? []).filter((e) => e.status === 'active').map((e) => ({ id: e.id as string, name: circleName(e.circles), type: (e.circles as unknown as { type: string } | null)?.type ?? '' }));
  const { data: progressRaw, error: progressError } = await supabase.rpc('get_student_progress', { p_student: id });
  if (progressError && progressError.message !== 'forbidden') throw new Error(progressError.message);
  const { data: attendanceRaw, error: attendanceError } = await supabase.rpc('get_student_attendance_summary', { p_student: id });
  if (attendanceError && attendanceError.message !== 'forbidden') throw new Error(attendanceError.message);

  const attEnd = `${attMonth.key}-${String(new Date(Date.UTC(Number(attMonth.key.slice(0, 4)), Number(attMonth.key.slice(5)), 0)).getUTCDate()).padStart(2, '0')}`;
  // spec/115: أسابيع الرصد الأسبوعي المنتهية في الشهر
  const { data: weekRows } = await supabase
    .from('weekly_attendance')
    .select('id, week_start, week_end, days_present, days_absent, note, circles(name, group_note)')
    .eq('student_id', id)
    .gte('week_end', attMonth.first)
    .lte('week_end', attEnd)
    .order('week_end', { ascending: false });
  const { data: attRows } = await supabase
    .from('student_attendance')
    .select('id, work_date, status, note, circles(name, group_note)')
    .eq('student_id', id)
    .gte('work_date', attMonth.first)
    .lte('work_date', attEnd)
    .order('work_date', { ascending: false });
  const progress = progressRaw as ProgressData | null;
  // خريطة المصحف (D161): نسب الأجزاء من نطاقات الحفظ، والمحفوظ قبل الالتحاق
  const { data: quranMapRaw } = await supabase.rpc('student_quran_map', { p_student: id });
  const quranMap = (quranMapRaw ?? null) as QuranMapData | null;
  const att = attendanceRaw as AttendanceSummary | null;
  // بيانات الطالب من نموذج «بيانات الطلاب» + ما أُنجز من خطته الشهرية + المحفظ والمركز والحلقة من تسجيلاته
  const { data: detailsRaw } = await supabase.rpc('get_student_details', { p_student: id });
  const details = await withFullNationalId(supabase, user.id, id, (detailsRaw ?? null) as StudentDetailsData | null);
  let planDone = 0;
  if (details?.plan_month) {
    const from = details.plan_month;
    const d = new Date(`${from}T00:00:00Z`);
    const to = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + 1, 1)).toISOString().slice(0, 10);
    const { data: planRows } = await supabase.from('student_work').select('quarters').eq('student_id', id).eq('kind', details.plan_kind ?? 'new_memorization').is('voided_at', null).gte('work_date', from).lt('work_date', to);
    planDone = (planRows ?? []).reduce((n, r) => n + r.quarters, 0);
  }
  const activeCircleIds = (enrollments ?? []).filter((e) => e.status === 'active').map((e) => (e.circles as unknown as { id: string } | null)?.id).filter(Boolean) as string[];
  const { data: placeRows } = activeCircleIds.length
    ? await supabase.from('circles').select('id, name, centers(name), circle_teachers(kind, valid_to, profiles(full_name))').in('id', activeCircleIds)
    : { data: [] as { id: string; name: string; centers: unknown; circle_teachers: unknown }[] };
  const placements = (placeRows ?? []).map((c) => ({
    circle: c.name,
    center: (c.centers as { name: string } | null)?.name ?? '',
    teacher: ((c.circle_teachers as { kind: string; valid_to: string | null; profiles: { full_name: string } | null }[] | null) ?? []).find((t) => t.kind === 'main' && !t.valid_to)?.profiles?.full_name ?? null,
  }));
  const p = progress?.progress ?? null;
  const st = STUDENT_STATUS[student.status]!;
  const canManage = can(me, 'students.manage', centerId);
  // D173: من يعدّل الطالب (صلاحية في «الصلاحيات» لكل الأدوار افتراضياً) يفتح الشاشة الموحَّدة
  const rights = ((await supabase.rpc('student_edit_rights', { p_student: id })).data ?? {}) as { edit?: boolean; edit_progress?: boolean };
  const editHref = rights.edit ? `/students/${id}/edit` : undefined;
  const activeCircles = (enrollments ?? []).filter((e) => e.status === 'active').map((e) => e.circles as unknown as { id: string; name: string; group_note: string | null } | null).filter((c) => !!c).map((c) => ({ id: c.id, name: circleLabel(c.name, c.group_note) }));

  // خريطة الأجزاء الثلاثين: مؤكَّد إتمامه، والجزء الحالي، وما بعده
  const done = new Set((progress?.completions ?? []).map((c) => c.juz));
  const current = p?.current_juz ?? 1;
  const attTotal = att ? att.present + att.late + att.absent + att.excused : 0;
  const attPct = att && attTotal ? Math.round(((att.present + att.late) / attTotal) * 100) : null;
  const dailyPages = progress ? progress.last_7_days.new_quarters / 4 / 7 : 0;

  const figma = (await getTemplate()) === 'figma';
  // بيانات الطالب للقراءة: تُرى دون فتح نموذج التعديل
  const facts: [string, string | null][] = details
    ? [
        ['تاريخ الميلاد', details.birth_date],
        ['الجنس', GENDER[details.gender] ?? null],
        ['رقم الهوية', details.national_id],
        ['واتساب', details.whatsapp ? details.whatsapp.replace(/^[+]/, '00') : null],
        ['البرنامج', programs.enrollments.filter((e) => e.status === 'active').map(programLabel).join('، ') || null],
        ['طريقة التعلم', details.delivery_mode ? (DELIVERY[details.delivery_mode] ?? details.delivery_mode) : null],
        ['المحفوظ عند الالتحاق', details.memorized_juz != null ? `${details.memorized_juz} جزءاً` : null],
        ['الخطة الشهرية', details.plan_quarters != null ? `${formatQuarters(details.plan_quarters)}${details.plan_month ? ` · أُنجز منها ${formatQuarters(planDone)}` : ''}` : null],
        ['دورات الأحكام', details.ahkam_courses.length ? details.ahkam_courses.map((k) => AHKAM[k] ?? k).join('، ') : null],
      ]
    : [];
  const centerName = (student.centers as unknown as { name: string } | null)?.name ?? '—';
  const teacherName = placements.find((x) => x.teacher)?.teacher ?? null;
  const thisMonth = new Date().toISOString().slice(0, 7);
  // حفظ الشهر الجاري من سجل الأعمال نفسه (التقرير الشهري قد لا يكون أُنشئ بعد فيظهر صفراً)
  const { data: monthWork } = await supabase.from('student_work').select('quarters').eq('student_id', id).eq('kind', 'new_memorization').is('voided_at', null).gte('work_date', `${thisMonth}-01`).throwOnError();
  const monthNew = (monthWork ?? []).reduce((n, r) => n + r.quarters, 0);
  // المعلم وحده (D145): بطاقات بدل المؤشرات والتبويبات
  const teacherOnly = me.memberships.some((m) => m.role === 'teacher') && !isAttendanceManager(me);
  // ملف الطالب للمعلم (D147): البرنامج من تسجيله القائم، وترتيبه في حلقته، وتقدمه نسبةً إلى خطة الشهر
  const mainEnroll = programs.enrollments.find((e) => e.status === 'active') ?? null;
  const { data: rankRaw } = teacherOnly ? await supabase.rpc('student_circle_rank', { p_student: id }) : { data: null };
  // زر «إرسال لولي الأمر» الشهري (D157): لمعلم الطالب أو من يرصد في حلقته
  const { data: guardianRaw } = teacherOnly ? await supabase.rpc('guardian_monthly_status', { p_student: id }) : { data: null };
  const rank = ((rankRaw ?? []) as { rank: number; total: number }[])[0] ?? null;
  const planQ = details?.month_plan ?? null;
  const pages = (q: number) => String(Math.round((q / 4) * 100) / 100);
  // المنجز من الخطة بنوع عمل برنامجه (D148): حفظ جديد، أو قراءة، أو تثبيت
  const planWork = Number(details?.plan_done ?? monthNew);
  const planPct = planQ ? Math.round((planWork / planQ) * 100) : null;
  // زر «نقل الطالب» بارزاً (D154): لمعلم حلقته ولمن يدير التسجيل في مركزه، وإن كان له طلب قائم يفتحه
  const openTransfer = transfers.some((r) => r.status === 'pending' || r.status === 'pending_target');
  const transferBtn = (teacherOnly || can(me, 'enrollments.manage', centerId)) && activeCircles.length ? { href: `/students/${id}/transfer`, label: openTransfer ? 'طلب نقل قائم' : 'نقل الطالب' } : undefined;
  const phoneShow = (full: string | null | undefined, last4: string | null | undefined) => (full ? full.replace(/^[+]/, '00') : last4 ? `••••${last4}` : '—');

  return (
    <div className="space-y-6">
      {/* الترويسة: من الطالب وأين يدرس ومع من */}
      {teacherOnly ? (
        <TeacherStudentHero
          name={profile.full_name}
          main={mainEnroll?.type === 'course' ? 'قسم الدورات' : 'قسم التحفيظ'}
          sub={mainEnroll ? (mainEnroll.type === 'course' ? (mainEnroll.course_name ?? '—') : (mainEnroll.program_name ?? 'تحفيظ')) : '—'}
          editHref={`/students/${id}/edit`}
          transfer={transferBtn}
        />
      ) : (
      <EntityHero
        back={screenHidden(me, 'students') ? { href: '/centers', label: 'المراكز' } : { href: '/students', label: 'كل الطلاب' }}
        title={profile.full_name}
        actions={
          transferBtn || can(me, 'audit.read') ? (
            <div className="flex flex-wrap gap-2">
              {transferBtn ? (
                <Link href={transferBtn.href} className="inline-flex h-10 items-center rounded-xl bg-gold-gradient px-4 text-sm font-extrabold text-navy-900 shadow-card transition hover:opacity-90">
                  {transferBtn.label}
                </Link>
              ) : null}
              <AuditLink subject={id} show={can(me, 'audit.read')} />
            </div>
          ) : undefined
        }
        avatar={profile.full_name.trim().charAt(0)}
        meta={
          <>
            <Link href={`/centers/${centerId}`} className="hover:underline">{centerName}</Link>
            {activeCircles.map((c) => (
              <Link key={c.id} href={`/circles/${c.id}`} className="font-bold text-gold-300 hover:underline">{c.name}</Link>
            ))}
            {teacherName ? <span>المعلم: {teacherName}</span> : null}
            <span className="tabular-nums">انضم في {student.joined_at}</span>
            {profile.username ? <span dir="ltr" className="font-mono text-xs">@{profile.username}</span> : null}
          </>
        }
        badges={
          <>
            <Badge tone={st.tone === 'navy' ? 'navy' : st.tone}>{st.label}</Badge>
            {p?.completed_quran ? <Badge tone="green">أتمّ حفظ القرآن كاملاً</Badge> : null}
            {p ? <Badge tone="gray">{p.direction === 'desc' ? 'حفظ تصاعدي' : 'حفظ تنازلي'} من الجزء {p.start_juz}</Badge> : null}
            {profile.gender ? <Badge tone="gray">{GENDER[profile.gender]}</Badge> : null}
            {student.pending_identity ? <Badge tone="gold">بيانات ناقصة: رقم الهوية</Badge> : null}
          </>
        }
      />
      )}

      {/* تنبيه استحقاق إتمام الجزء: إجراء ينتظر المعلم */}
      {p?.juz_completion_pending ? (
        <div className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-gold bg-gold-soft px-5 py-4">
          <p className="text-sm font-bold text-navy">
            بلغ حد الجزء {p.current_juz} ({formatQuarters(p.quarters_in_current_juz)} من {formatQuarters(p.juz_limit_quarters)}): يحتاج تأكيد الإتمام من شاشة الحلقة.
          </p>
          {activeCircles[0] ? (
            <Link href={`/circles/${activeCircles[0].id}/day`} className="inline-flex h-10 items-center rounded-xl bg-navy px-4 text-sm font-bold text-white">
              فتح شاشة الحلقة
            </Link>
          ) : null}
        </div>
      ) : null}

      {/* أربعة مؤشرات بمعانٍ مختلفة */}
      {teacherOnly ? (
        <StudentCards
          tab={tab}
          d={{
            editHref: `/students/${id}/edit`,
            info: {
              circle: activeCircles.map((c) => c.name).join('، ') || '—',
              center: (student.centers as unknown as { name: string } | null)?.name ?? '—',
              login: profile.username ?? '—',
              phone: phoneShow(details?.whatsapp, details?.whatsapp_last4),
              guardianPhone: phoneShow(details?.guardian_phone, details?.guardian_phone_last4),
            },
            progress: {
              juz: p?.current_juz ?? '—',
              total: p ? formatQuarters(p.total_new_quarters) : '—',
              month: formatQuarters(monthNew),
              att: attPct === null ? '—' : `${attPct}%`,
              plan: planQ ? formatQuarters(planQ) : '—',
              doneText: planQ ? `${pages(planWork)} من ${pages(planQ)} صفحة · ${planPct}%` : null,
              percent: planPct,
            },
            attendance: att && attTotal ? { present: att.present, late: att.late, absent: att.absent, excused: att.excused, pct: attPct === null ? '—' : `${attPct}%` } : null,
            exams: { count: examResults.length, last: examResults[0] ? `${examResults[0].title}: ${examResults[0].grade ?? examResults[0].total}` : '—' },
            rank: rank ? { rank: rank.rank, total: rank.total } : null,
            guardian: guardianRaw ? { studentId: id, state: guardianRaw as GuardianMonthlyState } : null,
          }}
        />
      ) : (
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <Kpi label="الجزء الحالي" value={p?.current_juz ?? '—'} hint={p ? `${formatQuarters(p.quarters_in_current_juz)} من ${formatQuarters(p.juz_limit_quarters)}` : 'لم تبدأ خطة الحفظ'} icon="book" accent="gold">
          {p ? (
            <div className="mt-3">
              <Meter value={p.quarters_in_current_juz} max={p.juz_limit_quarters} label="تقدم الجزء الحالي" />
            </div>
          ) : null}
        </Kpi>
        <Kpi label="الأجزاء المؤكَّدة" value={done.size} unit="من 30" hint={p ? `إجمالي الحفظ ${formatQuarters(p.total_new_quarters)} · المراجعة ${formatQuarters(p.total_review_quarters)}` : undefined} icon="check" accent="navy" />
        <Kpi
          label="الحفظ هذا الشهر"
          value={formatQuarters(monthNew)}
          hint={progress ? `آخر 7 أيام: ${formatQuarters(progress.last_7_days.new_quarters)} · ${dailyPages.toFixed(1)} صفحة يومياً` : undefined}
          icon="chart"
          accent="green"
        />
        <Kpi label="الحضور (30 يوماً)" value={attPct === null ? '—' : `${attPct}%`} hint={att && attTotal ? `حاضر ${att.present} · غائب ${att.absent}` : 'لا حضور مسجَّل بعد'} icon="clock" accent="info" />
      </div>
      )}

      {/* الحلقات والدورات الملتحق بها (بطلب المالك): ظاهرة دائماً تحت الترويسة، الحالية أولاً ثم السابقة */}
      {teacherOnly ? null : (
      <Section title="الحلقات والدورات" subtitle="ما التحق به الطالب الآن، وما سبق">
        {enrollments?.length ? (
          <ul className="grid gap-3 md:grid-cols-2">
            {enrollments.map((e) => {
              const c = e.circles as unknown as { id: string; name: string; type: string; sub_code: string | null; group_note: string | null; centers: { name: string } | null; circle_teachers: { kind: string; valid_to: string | null; profiles: { full_name: string } | null }[] } | null;
              if (!c) return null;
              const teacher = c.circle_teachers?.find((t) => t.kind === 'main' && !t.valid_to)?.profiles?.full_name ?? null;
              const on = e.status === 'active';
              return (
                <li key={e.id}>
                  <Link href={circleHref(c)} className={`block rounded-2xl border border-line bg-white p-4 shadow-card transition hover:shadow-hover ${kindStripe(c.type)} ${on ? '' : 'opacity-70'}`}>
                    <div className="flex flex-wrap items-start justify-between gap-2">
                      <div className="min-w-0">
                        <div className="truncate text-base font-extrabold text-navy">
                          {c.name}
                          {c.sub_code ? <span className="ms-1.5 rounded bg-gold-soft px-1.5 text-[11px] font-bold text-gold-700">{c.sub_code}</span> : null}
                          {c.group_note ? <span className="ms-1.5 text-[11px] font-normal text-ink-muted">- {c.group_note}</span> : null}
                        </div>
                        <div className="text-xs text-ink-muted">{c.centers?.name ?? ''}{teacher ? ` · ${teacher}` : ''}</div>
                      </div>
                      <span className="flex items-center gap-1.5"><KindTag type={c.type} />{on ? <EnrollmentStateBadge s={e} /> : null}<Badge tone={on ? 'green' : 'gray'}>{on ? 'ملتحق الآن' : e.status === 'transferred' ? 'منقول' : 'انتهى'}</Badge></span>
                    </div>
                    {programOf.get(e.id) ? <div className="mt-2 text-sm font-bold text-gold-700">البرنامج: {programOf.get(e.id)}</div> : null}
                    <div className="mt-1 text-xs text-ink-muted tabular-nums">من {e.start_date}{e.end_date ? ` إلى ${e.end_date}` : ''}</div>
                  </Link>
                </li>
              );
            })}
          </ul>
        ) : (
          <Empty>لم يُسجَّل في أي حلقة أو دورة بعد.</Empty>
        )}
      </Section>
      )}

      {transfers.length ? (
        <Section title="طلبات النقل والضم" subtitle={openTransfer ? 'طلب ينتظر الاعتماد' : 'سجل طلبات نقل الطالب'}>
          <TransferRequests rows={transfers} />
        </Section>
      ) : null}

      {programs.progress.length || programs.changes.length || programs.enrollments.some((e) => e.status !== 'active') ? (
        <Section title="البرامج والتقدّم" subtitle="تقدّم الطالب في كل برنامج، وسجل برامجه السابقة">
          <StudentPrograms h={programs} canCancel={canManageEnroll} />
        </Section>
      ) : null}

      {teacherOnly ? null : <TabBar base={`/students/${id}`} tabs={TABS} current={tab} label="أقسام الطالب" />}

      {tab === 'progress' ? (
        <div className="space-y-6">
          {p ? (
            <Section title="خريطة المصحف الشريف" subtitle="الأجزاء الثلاثون: المؤكَّد إتمامه، والمحفوظ سابقاً، والجزء الذي يحفظه الآن ونسبة ما سُجّل من كل جزء، والمتبقي">
              <QuranMap done={done} current={current} map={quranMap} />
            </Section>
          ) : null}

          {monthly.length ? (
            <Section title="التقارير الشهرية" subtitle="ما رصده المحفظ لكل شهر: الحفظ والمراجعة وملاحظاته">
              <ul className="grid gap-3 md:grid-cols-2">
                {monthly.map((m) => (
                  <li key={m.id} className="rounded-2xl border border-line bg-white p-4 shadow-card">
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <Link href={`/reports/monthly/${m.id}`} className="font-extrabold text-navy hover:underline">
                        {new Date(`${m.period}T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' })}
                      </Link>
                      <Badge tone={m.status === 'approved' ? 'green' : 'gold'}>{m.status === 'approved' ? 'معتمد' : 'مسودة'}</Badge>
                    </div>
                    <p className="text-xs text-ink-muted">{m.circle}</p>
                    <div className="mt-3 grid grid-cols-2 gap-2 text-center">
                      <div className="rounded-xl bg-gold-soft py-2">
                        <div className="text-lg font-extrabold tabular-nums text-gold-700">{formatQuarters(m.newQ)}</div>
                        <div className="text-[11px] font-bold text-ink-muted">حفظ جديد</div>
                      </div>
                      <div className="rounded-xl bg-ok-bg py-2">
                        <div className="text-lg font-extrabold tabular-nums text-ok-fg">{formatQuarters(m.reviewQ)}</div>
                        <div className="text-[11px] font-bold text-ink-muted">مراجعة</div>
                      </div>
                    </div>
                    {m.notes ? <p className="mt-3 text-sm leading-relaxed text-ink">{m.notes}</p> : null}
                  </li>
                ))}
              </ul>
            </Section>
          ) : null}

          {progress?.open_assignments.length ? (
            <Section title="الواجبات المفتوحة">
              <ul className="grid gap-2 md:grid-cols-2">
                {progress.open_assignments.map((a) => (
                  <li key={a.id} className="rounded-xl border border-warn-bd bg-warn-bg p-3 text-sm">
                    <div className="font-bold text-warn-fg">
                      {formatQuarters(a.quarters)} <span className="text-xs font-normal tabular-nums text-ink-muted">· {a.work_date}</span>
                    </div>
                    {a.note ? <p className="mt-0.5 text-ink-muted">{a.note}</p> : null}
                  </li>
                ))}
              </ul>
            </Section>
          ) : null}

          <Section title="سجل الأعمال الأخيرة" subtitle="آخر ما سُجّل للطالب من حفظ ومراجعة وواجبات">
            {recentWork?.length ? (
              <Table head={['التاريخ', 'النوع', 'المقدار', 'الموضع', 'الحلقة', 'ملاحظة']}>
                {recentWork.map((w) => {
                  const k = WORK_KIND[w.kind] ?? { label: w.kind, tone: 'navy' as const };
                  return (
                    <tr key={w.id}>
                      <td className={`${td} tabular-nums`}>{w.work_date}</td>
                      <td className={td}><Badge tone={k.tone}>{k.label}</Badge></td>
                      <td className={`${td} font-bold`}>{formatQuarters(w.quarters)}</td>
                      <td className={`${td} text-sm`}>{formatRange(w.start_idx, w.end_idx) ?? '—'}</td>
                      <td className={td}>{circleName(w.circles)}</td>
                      <td className={`${td} text-ink-muted`}>{w.note ?? '—'}</td>
                    </tr>
                  );
                })}
              </Table>
            ) : (
              <Empty>لا أعمال مسجَّلة بعد.</Empty>
            )}
          </Section>
        </div>
      ) : null}

      {tab === 'attendance' ? (
        <Section title={`حضور ${attMonth.label}`} subtitle="اختر الشهر لعرض أيامه">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <div className="mb-4">
              <MonthBar month={attMonth} base={`/students/${id}`} keep={{ tab: 'attendance' }} />
            </div>
            {attRows?.length || weekRows?.length ? (
              <Table head={['التاريخ', 'الحلقة', 'الحالة', 'ملاحظة']}>
                {(weekRows ?? []).map((w) => (
                  <tr key={w.id}>
                    <td className={`${td} tabular-nums`}>من {w.week_start} إلى {w.week_end}</td>
                    <td className={td}>{circleName(w.circles)}</td>
                    <td className={td}><Badge tone={w.days_absent === 0 ? 'green' : w.days_present === 0 ? 'red' : 'amber'}>{weekStatusText(w) ?? '—'}</Badge></td>
                    <td className={`${td} text-ink-muted`}>{w.note ?? '—'}</td>
                  </tr>
                ))}
                {(attRows ?? []).map((a) => {
                  const t = ATT[a.status] ?? { label: a.status, tone: 'gray' as const };
                  return (
                    <tr key={a.id}>
                      <td className={`${td} tabular-nums`}>{a.work_date}</td>
                      <td className={td}>{circleName(a.circles)}</td>
                      <td className={td}><Badge tone={t.tone}>{t.label}</Badge></td>
                      <td className={`${td} text-ink-muted`}>{a.note ?? '—'}</td>
                    </tr>
                  );
                })}
              </Table>
            ) : (
              <Empty>لا حضور مرصود في هذا الشهر.</Empty>
            )}
          </div>
        </Section>
      ) : null}

      {tab === 'exams' ? (
        <Section title="نتائج الاختبارات" subtitle="النتائج المعتمدة فقط">
          {examResults.length ? (
            <Table head={['الاختبار', 'التاريخ', 'الدرجة', 'التقدير', 'النتيجة']}>
              {examResults.map((r) => (
                <tr key={r.exam_id}>
                  <td className={td}>
                    <Link href={`/exams/${r.exam_id}`} className="font-bold text-navy hover:underline">{r.title}</Link>
                  </td>
                  <td className={`${td} tabular-nums`}>{r.approved_at?.slice(0, 10) ?? '—'}</td>
                  <td className={`${td} font-bold tabular-nums`}>{r.total}</td>
                  <td className={td}>{r.grade}</td>
                  <td className={td}><Badge tone={r.passed ? 'green' : 'red'}>{r.passed ? 'ناجح' : 'راسب'}</Badge></td>
                </tr>
              ))}
            </Table>
          ) : (
            <Empty>لا نتائج معتمدة بعد.</Empty>
          )}
        </Section>
      ) : null}

      {tab === 'info' ? (
        <div className="grid gap-6 xl:grid-cols-[1fr_22rem]">
          <div className="space-y-6">
            {details ? (
              figma ? (
                <Section title="بيانات الطالب">
                  <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
                    <dl className="mb-5 grid gap-x-8 gap-y-3 border-b border-line pb-5 text-sm md:grid-cols-2">
                      {facts.map(([k, v]) => (
                        <div key={k} className="flex flex-wrap gap-x-2">
                          <dt className="font-bold text-gold-700">{k} :</dt>
                          <dd className="font-bold text-navy" dir={k === 'رقم الهوية' || k === 'واتساب' || k === 'تاريخ الميلاد' ? 'ltr' : undefined}>{v || <span className="font-normal text-ink-muted">—</span>}</dd>
                        </div>
                      ))}
                    </dl>
                    {editHref ? (
                      <Link href={editHref} className="inline-flex h-10 items-center rounded-xl border border-navy px-4 text-sm font-bold text-navy transition hover:bg-navy-50">
                        تعديل بيانات الطالب
                      </Link>
                    ) : null}
                  </div>
                </Section>
              ) : (
                <StudentDetailsCard details={details} editHref={editHref} planDoneQuarters={planDone} placements={placements} />
              )
            ) : null}

            <Section title="التسجيل في الحلقات">
              {can(me, 'settings.manage') ? (
                <Link href={`/elrean/applications/manage?student=${id}`} className="mb-3 me-4 inline-block text-sm font-bold text-navy hover:underline">
                  طلبات الالتحاق بالدورات
                </Link>
              ) : null}
              {enrollments?.some((e) => can(me, 'enrollments.manage', e.center_id as string)) ? (
                <Link href={`/students/${id}/learning-subscriptions`} className="inline-block pb-3 text-sm font-bold text-navy hover:underline">
                  اشتراكات التعلّم
                </Link>
              ) : null}
              {enrollments?.length ? (
                <Table head={['الحلقة', 'البرنامج', 'من', 'إلى', 'الحالة', '']}>
                  {enrollments.map((e) => {
                    const c = e.circles as unknown as { id: string; name: string; type: string } | null;
                    return (
                      <tr key={e.id}>
                        <td className={td}>{c ? <span className="flex flex-wrap items-center gap-2"><Link href={`/circles/${c.id}`} className="font-bold text-navy hover:underline">{circleName(c)}</Link><KindTag type={c.type} short /></span> : '—'}</td>
                        <td className={td}><EnrollmentProgram enrollmentId={e.id} version={e.version} program={e.program as string | null} options={((e.circles as unknown as { programs: string[] } | null)?.programs) ?? []} editable={e.status === 'active' && can(me, 'enrollments.manage', centerId)} today={programToday.get(e.id) ?? e.start_date} minDate={can(me, 'settings.manage') ? e.start_date : (programToday.get(e.id) ?? e.start_date)} /></td>
                        <td className={`${td} tabular-nums`}>{e.start_date}</td>
                        <td className={`${td} tabular-nums`}>{e.end_date ?? '—'}</td>
                        <td className={td}><span className="flex flex-wrap items-center gap-1.5"><Badge tone={e.status === 'active' ? 'green' : 'gray'}>{e.status === 'active' ? 'قائم' : e.status === 'ended' ? 'منتهٍ' : 'منقول'}</Badge>{e.status === 'active' ? <EnrollmentStateBadge s={e} showRegular /> : null}</span>{e.status === 'active' && (can(me, 'enrollments.state', e.center_id as string) || me.memberships.some((m) => m.role === 'teacher' && m.center_id === e.center_id)) ? <EnrollmentStateButton enrollmentId={e.id} current={e} /> : null}</td>
                        <td className={td}>{e.status === 'active' && can(me, 'enrollments.manage', centerId) ? <EndEnrollment enrollmentId={e.id} version={e.version} /> : null}</td>
                      </tr>
                    );
                  })}
                </Table>
              ) : (
                <Empty>غير مسجَّل في أي حلقة.</Empty>
              )}
              {programExams.length ? (
                <div className="mt-4">
                  <h3 className="mb-2 text-sm font-extrabold text-navy">اختبارات البرامج السابقة</h3>
                  <p className="mb-2 text-xs text-ink-muted">نتائج قديمة مسجّلة قبل اختبار اللجنة، للاطلاع فقط.</p>
                  <ul className="grid gap-1 text-sm">
                    {programExams.map((x) => (
                      <li key={x.id} className="flex flex-wrap gap-2 border-b border-line py-1.5">
                        <span className="tabular-nums text-ink-muted">{x.exam_date}</span>
                        <span className="font-bold text-navy">{x.program_name}</span>
                        <span className="tabular-nums">{x.mark} من 100</span>
                        <span className={x.passed ? 'font-bold text-ok-fg' : 'font-bold text-bad-fg'}>{x.passed ? `ناجح ← ${x.next_program_name ?? ''}` : 'راسب'}</span>
                        <span className="text-ink-muted">{[x.recorded_by_name, x.notes].filter(Boolean).join(' · ')}</span>
                      </li>
                    ))}
                  </ul>
                </div>
              ) : null}
              {stateLog?.length ? (
                <div className="mt-4">
                  <h3 className="mb-2 text-sm font-extrabold text-navy">سجل حالة التسجيل</h3>
                  <ul className="grid gap-1 text-sm">
                    {stateLog.map((l) => (
                      <li key={l.id} className="flex flex-wrap gap-2 border-b border-line py-1.5">
                        <span className="tabular-nums text-ink-muted">{String(l.changed_at).slice(0, 10)}</span>
                        <span className="font-bold text-navy">{(l.circles as unknown as { name: string } | null)?.name ?? ''}</span>
                        <span>{l.from_state} ← {l.to_state}</span>
                        <span className="text-ink-muted">{STATE_SOURCE[l.source as string] ?? l.source}{l.reason ? ` · ${l.reason}` : ''}</span>
                      </li>
                    ))}
                  </ul>
                </div>
              ) : null}
              {can(me, 'enrollments.manage', centerId) && student.status === 'active' ? <EnrollInCircle studentId={id} circles={circleOptions} hifzNow={activeEnrollOpts.find((e) => e.type === 'hifz')?.name ?? null} /> : null}
              {can(me, 'enrollments.manage', centerId) && student.status === 'active' ? <TransferStudentCircle studentId={id} enrollments={activeEnrollOpts} circles={circleOptions.map((c) => ({ id: c.id, name: c.name, type: c.type as string }))} /> : null}
              {canCross && student.status === 'active' ? <TransferStudentCenter studentId={id} version={student.version} centers={otherCenters ?? []} /> : null}
            </Section>
          </div>

          <aside className="space-y-6">

            <Card title="أولياء الأمور">
              {guardians?.length ? (
                <ul className="mb-3 divide-y divide-line-soft text-sm">
                  {guardians.map((g) => {
                    const gp = g.profiles as unknown as { full_name: string; phone: string | null } | null;
                    return (
                      <li key={g.guardian_id} className="flex flex-wrap items-center justify-between gap-2 py-2.5">
                        <span>
                          <span className="font-bold text-navy">{gp?.full_name ?? '—'}</span>
                          <span dir="ltr" className="ms-2 font-mono text-xs text-ink-muted">{gp?.phone}</span>{' '}
                          <Badge tone={g.is_primary ? 'amber' : 'gray'}>{g.is_primary ? 'الأساسي' : GUARDIAN_RELATION[g.relation]}</Badge>
                        </span>
                        {can(me, 'guardians.link', centerId) ? (
                          <span className="flex gap-1.5">
                            {g.is_primary ? null : <SetPrimaryGuardian guardianId={g.guardian_id} studentId={id} relation={g.relation} />}
                            <UnlinkGuardian guardianId={g.guardian_id} studentId={id} />
                          </span>
                        ) : null}
                      </li>
                    );
                  })}
                </ul>
              ) : (
                <p className="mb-3 text-sm text-ink-muted">لم يُربط ولي أمر بعد.</p>
              )}
              {can(me, 'users.create_guardian', centerId) && can(me, 'guardians.link', centerId) ? <GuardianCreate studentId={id} centerId={centerId} /> : null}
            </Card>

            {canManage || profile.username ? (
              <Card title="الحساب">
                {canManage ? <StatusForm studentId={id} status={student.status} version={student.version} /> : null}
                {student.pending_identity ? (
                  <p className={`text-sm font-bold text-gold-700 ${canManage ? 'mt-4 border-t border-line-soft pt-4' : ''}`}>
                    حسابه موقوف باسم دخول مؤقت ({profile.username}) حتى يُدخَل رقم هويته من «تعديل البيانات»، فيصير اسم دخوله رقم الهوية ويُفعَّل.
                  </p>
                ) : profile.username ? (
                  <div className={canManage ? 'mt-4 border-t border-line-soft pt-4' : ''}>
                    <AccountActions userId={profile.id} login={profile.username} active={profile.active} canReset canToggle={can(me, 'users.disable', centerId)} />
                    {canManage ? (
                      <div className="mt-4">
                        <ChangeUsername userId={profile.id} username={profile.username} />
                      </div>
                    ) : null}
                  </div>
                ) : null}
              </Card>
            ) : null}

            {me.global_roles.includes('admin') ? (
              <Card title="مسح الطالب بطلبه">
                <StudentErase studentId={id} profileId={profile.id} />
              </Card>
            ) : null}
          </aside>
        </div>
      ) : null}
    </div>
  );
}
