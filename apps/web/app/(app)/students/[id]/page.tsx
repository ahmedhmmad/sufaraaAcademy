import { UUID_RE } from '@/lib/uuid';
import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { EndEnrollment } from '@/app/(app)/circles/[id]/Ends';
import { Icon } from '@/components/icons';
import { Badge, Card, Empty, Meter, Table, td } from '@/components/ui';
import { GENDER, GUARDIAN_RELATION, STUDENT_STATUS } from '@/lib/labels';
import { can } from '@/lib/me';
import { formatQuarters } from '@/lib/quarters';
import { formatRange } from '@/lib/quran';
import { readNationalId } from '@/lib/server/national-id';
import { requireSession } from '@/lib/server/session';
import { MonthBar, monthOf } from '@/app/(app)/attendance/parts';
import { type AttendanceSummary, type ProgressData } from './ProgressSummary';
import { AccountActions } from '@/components/AccountActions';
import { StudentDetailsCard, type StudentDetailsData } from './StudentDetails';
import { getTemplate } from '@/lib/server/template';
import { FigmaStudentHero } from './FigmaStudentHero';
import { FigmaStudentEdit } from '@/components/FigmaForms';
import { EnrollInCircle, GuardianCreate, MemorizationPlanForm, SetPrimaryGuardian, StatusForm, UnlinkGuardian } from './StudentForms';

const WORK_KIND: Record<string, { label: string; tone: 'green' | 'navy' | 'gold' }> = {
  new_memorization: { label: 'حفظ جديد', tone: 'gold' },
  review: { label: 'مراجعة', tone: 'navy' },
  new_assignment: { label: 'واجب', tone: 'green' },
};

const ATT: Record<string, { label: string; tone: 'green' | 'gold' | 'red' | 'gray' }> = {
  present: { label: 'حاضر', tone: 'green' },
  late: { label: 'متأخر', tone: 'gold' },
  absent: { label: 'غائب', tone: 'red' },
  excused: { label: 'معذور', tone: 'gray' },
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

export default async function StudentPage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ m?: string }> }) {
  const { id } = await params;
  const attMonth = monthOf((await searchParams).m);
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me, user } = await requireSession();

  const { data: student } = await supabase
    .from('students')
    .select('*, centers(name), profiles!students_profile_id_fkey(id, full_name, username, gender, birth_date, active)')
    .eq('id', id)
    .maybeSingle()
    .throwOnError();
  if (!student) notFound();

  const centerId = student.home_center_id as string;
  const profile = student.profiles as unknown as { id: string; full_name: string; username: string | null; gender: string | null; birth_date: string | null; active: boolean };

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
    .select('report_id, new_quarters, review_quarters, attendance_days, teacher_notes, monthly_reports!inner(period, status, circles(name))')
    .eq('student_id', id);
  const monthly = (mrRows ?? [])
    .map((r) => {
      const m = r.monthly_reports as unknown as { period: string; status: string; circles: { name: string } | null };
      return { id: r.report_id as string, period: m.period, status: m.status, circle: m.circles?.name ?? '', newQ: r.new_quarters as number, reviewQ: r.review_quarters as number, notes: r.teacher_notes as string | null };
    })
    .sort((a, b) => b.period.localeCompare(a.period));
  const [{ data: enrollments }, { data: guardians }, { data: openCircles }, { data: recentWork }] = await checkedAll([
    supabase
      .from('enrollments')
      .select('id, status, version, start_date, end_date, circles(id, name, type)')
      .eq('student_id', id)
      .order('start_date', { ascending: false }),
    supabase.from('guardian_students').select('guardian_id, relation, is_primary, profiles(full_name, phone)').eq('student_id', id),
    can(me, 'enrollments.manage', centerId)
      ? supabase.from('circles').select('id, name, type, capacity, circle_teachers(kind, valid_to, profiles(full_name)), enrollments(status)').eq('center_id', centerId).eq('active', true).order('name')
      : Promise.resolve({ data: [] as { id: string; name: string; type: string; capacity: number | null; circle_teachers: unknown; enrollments: unknown }[] }),
    supabase
      .from('student_work')
      .select('id, work_date, kind, quarters, note, start_idx, end_idx, circles(name)')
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
      teacher: ((c.circle_teachers as { kind: string; valid_to: string | null; profiles: { full_name: string } | null }[] | null) ?? []).find((t) => t.kind === 'main' && !t.valid_to)?.profiles?.full_name ?? null,
      enrolled: ((c.enrollments as { status: string }[] | null) ?? []).filter((e) => e.status === 'active').length,
    }));
  const { data: progressRaw, error: progressError } = await supabase.rpc('get_student_progress', { p_student: id });
  if (progressError && progressError.message !== 'forbidden') throw new Error(progressError.message);
  const { data: attendanceRaw, error: attendanceError } = await supabase.rpc('get_student_attendance_summary', { p_student: id });
  if (attendanceError && attendanceError.message !== 'forbidden') throw new Error(attendanceError.message);

  const { data: attRows } = await supabase
    .from('student_attendance')
    .select('id, work_date, status, note, circles(name)')
    .eq('student_id', id)
    .gte('work_date', attMonth.first)
    .lte('work_date', `${attMonth.key}-${String(new Date(Date.UTC(Number(attMonth.key.slice(0, 4)), Number(attMonth.key.slice(5)), 0)).getUTCDate()).padStart(2, '0')}`)
    .order('work_date', { ascending: false });
  const progress = progressRaw as ProgressData | null;
  const att = attendanceRaw as AttendanceSummary | null;
  // بيانات الطالب من نموذج «بيانات الطلاب» + ما أُنجز من خطته الشهرية + المحفظ والمركز والحلقة من تسجيلاته
  const { data: detailsRaw } = await supabase.rpc('get_student_details', { p_student: id });
  const details = await withFullNationalId(supabase, user.id, id, (detailsRaw ?? null) as StudentDetailsData | null);
  let planDone = 0;
  if (details?.plan_month) {
    const from = details.plan_month;
    const d = new Date(`${from}T00:00:00Z`);
    const to = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + 1, 1)).toISOString().slice(0, 10);
    const { data: planRows } = await supabase.from('student_work').select('quarters').eq('student_id', id).eq('kind', 'new_memorization').is('voided_at', null).gte('work_date', from).lt('work_date', to);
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
  const activeCircles = (enrollments ?? []).filter((e) => e.status === 'active').map((e) => (e.circles as unknown as { id: string; name: string } | null)).filter(Boolean) as { id: string; name: string }[];

  // خريطة الأجزاء الثلاثين: مؤكَّد إتمامه، والجزء الحالي، وما بعده
  const done = new Set((progress?.completions ?? []).map((c) => c.juz));
  const current = p?.current_juz ?? 1;
  const attTotal = att ? att.present + att.late + att.absent + att.excused : 0;
  const attPct = att && attTotal ? Math.round(((att.present + att.late) / attTotal) * 100) : null;
  const dailyPages = progress ? progress.last_7_days.new_quarters / 4 / 7 : 0;

  const figma = (await getTemplate()) === 'figma';
  const initials = profile.full_name.trim().split(/s+/).slice(0, 2).map((x) => x[0]).join('');
  const centerName = (student.centers as unknown as { name: string } | null)?.name ?? '—';
  const teacherName = (() => {
    const pl = placements.find((x) => x.teacher);
    return pl?.teacher ?? null;
  })();
  return (
    <div className="space-y-6">
      {figma ? (
        <FigmaStudentHero
          name={profile.full_name}
          initials={initials}
          login={profile.username}
          status={student.status}
          center={centerName}
          centerId={centerId}
          circles={activeCircles}
          teacher={teacherName}
          joined={student.joined_at}
          studentId={id}
          canManage={can(me, 'students.manage', centerId)}
          memorizedPages={progress ? Math.round(((progress.progress?.total_new_quarters ?? 0) / 4) * 10) / 10 : 0}
          memorizedParts={progress ? Math.floor(((progress.progress?.total_new_quarters ?? 0) / 4) / 20) : 0}
        />
      ) : null}
      {/* ترويسة الطالب */}
      <div className={figma ? 'hidden' : undefined}>
      <section className="relative overflow-hidden rounded-2xl border border-line bg-white p-6 shadow-card">
        <div className="pointer-events-none absolute -start-12 -top-12 h-52 w-52 rounded-full bg-gold/10 blur-3xl" aria-hidden="true" />
        <div className="relative flex flex-col gap-5 lg:flex-row lg:items-center lg:justify-between">
          <div className="flex items-start gap-4">
            <span className="flex h-20 w-20 shrink-0 items-center justify-center rounded-2xl ui-avatar bg-navy-gradient text-4xl font-extrabold text-gold-300 shadow-md">{profile.full_name.trim().charAt(0)}</span>
            <div className="min-w-0">
              <div className="flex flex-wrap items-center gap-2">
                <h1 className="text-2xl font-extrabold text-primary-container sm:text-3xl">{profile.full_name}</h1>
                <Badge tone={st.tone === 'navy' ? 'navy' : st.tone}>{st.label}</Badge>
              </div>
              <div className="mt-2 flex flex-wrap items-center gap-x-4 gap-y-1 text-sm text-ink-muted">
                <span className="inline-flex items-center gap-1.5">
                  {Icon.pin('h-4 w-4 text-gold-600')} {(student.centers as unknown as { name: string } | null)?.name}
                </span>
                {activeCircles.map((c) => (
                  <Link key={c.id} href={`/circles/${c.id}`} className="inline-flex items-center gap-1.5 font-bold text-primary-container hover:underline">
                    {Icon.book('h-4 w-4 text-gold-600')} {c.name}
                  </Link>
                ))}
                <span className="tabular-nums">انضم في {student.joined_at}</span>
                {profile.username ? (
                  <span dir="ltr" className="font-mono text-xs">
                    @{profile.username}
                  </span>
                ) : null}
              </div>
              <div className="mt-3 flex flex-wrap gap-2">
                {p?.completed_quran ? <Badge tone="green">أتمّ حفظ القرآن كاملاً</Badge> : null}
                {p && p.juz_completion_pending ? <Badge tone="gold">بلغ حد الجزء: بانتظار تأكيد الإتمام</Badge> : null}
                {p ? <Badge tone="gray">{p.direction === 'desc' ? 'حفظ تنازلي' : 'حفظ تصاعدي'} من الجزء {p.start_juz}</Badge> : null}
                {done.size ? <Badge tone="navy">أتمّ {done.size} جزءاً معتمداً</Badge> : null}
                {profile.gender ? <Badge tone="gray">{GENDER[profile.gender]}</Badge> : null}
              </div>
            </div>
          </div>
          <Link href="/students" className="inline-flex h-10 items-center gap-2 self-start rounded-xl border-[1.5px] border-primary-container px-4 text-sm font-bold text-primary-container hover:bg-navy-50">
            كل الطلاب
          </Link>
        </div>
      </section>

      </div>
      {/* مؤشرات */}
      {p ? (
        <div className="grid grid-cols-2 gap-4 xl:grid-cols-4">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <div className="text-sm font-bold text-ink-muted">الجزء الحالي</div>
            <div className="mt-2 flex items-baseline gap-2">
              <span className="text-4xl font-extrabold tabular-nums text-primary-container">{p.current_juz}</span>
              <span className="text-xs text-ink-muted tabular-nums">
                {formatQuarters(p.quarters_in_current_juz)} من {formatQuarters(p.juz_limit_quarters)}
              </span>
            </div>
            <div className="mt-3">
              <Meter value={p.quarters_in_current_juz} max={p.juz_limit_quarters} label="تقدم الجزء الحالي" />
            </div>
          </div>
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <div className="text-sm font-bold text-ink-muted">إجمالي الحفظ</div>
            <div className="mt-2 text-3xl font-extrabold text-primary-container">{formatQuarters(p.total_new_quarters)}</div>
            <div className="mt-1 text-xs text-ink-muted">والمراجعة: {formatQuarters(p.total_review_quarters)}</div>
          </div>
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <div className="text-sm font-bold text-ink-muted">معدل الحفظ اليومي</div>
            <div className="mt-2 flex items-baseline gap-2">
              <span className="text-4xl font-extrabold tabular-nums text-primary-container">{dailyPages.toFixed(1)}</span>
              <span className="text-sm text-ink-muted">صفحة / يوم</span>
            </div>
            <div className="mt-1 text-xs text-ink-muted">آخر 7 أيام: حفظ {formatQuarters(progress!.last_7_days.new_quarters)}</div>
          </div>
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <div className="text-sm font-bold text-ink-muted">الانضباط (آخر 30 يوماً)</div>
            <div className="mt-2 flex items-baseline gap-2">
              <span className="text-4xl font-extrabold tabular-nums text-ok-fg">{attPct === null ? '—' : `${attPct}%`}</span>
            </div>
            <div className="mt-1 text-xs text-ink-muted">{att && attTotal ? `حاضر ${att.present} · متأخر ${att.late} · غائب ${att.absent} · معذور ${att.excused}` : 'لا حضور مسجَّل بعد'}</div>
          </div>
        </div>
      ) : null}

      <div className="grid gap-6 xl:grid-cols-[1fr_22rem]">
        <div className="space-y-6">
          {/* خريطة الأجزاء */}
          {p ? (
            <Card title="خريطة المصحف الشريف (30 جزءاً)" action={<span className="flex items-center gap-3 text-xs text-ink-muted"><span className="inline-flex items-center gap-1"><span className="h-3 w-3 rounded bg-primary-container" />مؤكَّد</span><span className="inline-flex items-center gap-1"><span className="h-3 w-3 rounded bg-gold-gradient" />قيد الحفظ</span><span className="inline-flex items-center gap-1"><span className="h-3 w-3 rounded border border-line bg-navy-50" />متبقٍّ</span></span>}>
              <div className="grid grid-cols-5 gap-2 sm:grid-cols-10">
                {Array.from({ length: 30 }, (_, i) => i + 1).map((j) => {
                  const isDone = done.has(j);
                  const isCurrent = j === current && !isDone;
                  const cls = isDone ? 'bg-primary-container text-gold-300' : isCurrent ? 'bg-gold-gradient text-navy-900 ring-2 ring-gold/40' : 'border border-line bg-navy-50 text-ink-muted';
                  return (
                    <div key={j} className={`flex aspect-square flex-col items-center justify-center rounded-xl text-center ${cls}`} title={isDone ? `الجزء ${j}: مؤكَّد` : isCurrent ? `الجزء ${j}: قيد الحفظ` : `الجزء ${j}`}>
                      <span className="text-lg font-extrabold tabular-nums leading-none">{j}</span>
                      <span className="mt-0.5 text-[10px] font-bold">{isDone ? 'مؤكَّد' : isCurrent ? 'الحالي' : 'جزء'}</span>
                    </div>
                  );
                })}
              </div>
              <p className="mt-3 text-xs text-ink-muted">يُحسب التقدم من الكميات المسجَّلة (بالأرباع) ويُؤكَّد كل جزء بقرار المعلم؛ لا يُشتق من مواضع الآيات.</p>
            </Card>
          ) : null}

          {details ? (figma ? (<section id="student-details" className="card"><h2 className="mb-3 text-base font-extrabold text-[#0f2352]">بيانات الطالب</h2><FigmaStudentEdit studentId={id} values={details} canManage={can(me, 'students.manage', centerId)} /></section>) : <StudentDetailsCard studentId={id} details={details} canManage={can(me, 'students.manage', centerId)} planDoneQuarters={planDone} placements={placements} />) : null}

          {monthly.length ? (
            <Card title="التقارير الشهرية" action={<Badge tone="gray">{monthly.length}</Badge>}>
              <ul className="divide-y divide-line">
                {monthly.map((m) => (
                  <li key={m.id} className="py-3 text-sm">
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <Link href={`/reports/monthly/${m.id}`} className="font-bold text-navy hover:underline">
                        {new Date(`${m.period}T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' })} · {m.circle}
                      </Link>
                      <Badge tone={m.status === 'approved' ? 'green' : 'gold'}>{m.status === 'approved' ? 'معتمد' : 'مسودة'}</Badge>
                    </div>
                    <p className="mt-1">
                      <span className="font-bold text-gold-700">الحفظ : </span>
                      <span className="text-navy">{formatQuarters(m.newQ)}</span>
                      <span className="ms-4 font-bold text-gold-700">المراجعة : </span>
                      <span className="text-navy">{formatQuarters(m.reviewQ)}</span>
                    </p>
                    {m.notes ? <p className="mt-1 text-ink-muted">{m.notes}</p> : null}
                  </li>
                ))}
              </ul>
            </Card>
          ) : null}

          {/* نتائج الاختبارات المعتمدة (4F-2) */}
          <Card title="نتائج الاختبارات" action={<Badge tone="gray">{examResults.length}</Badge>}>
            {examResults.length ? (
              <Table head={['الاختبار', 'التاريخ', 'الدرجة', 'التقدير', 'النتيجة']}>
                {examResults.map((r) => (
                  <tr key={r.exam_id}>
                    <td className={td}>
                      <Link href={`/exams/${r.exam_id}`} className="font-bold text-navy hover:underline">
                        {r.title}
                      </Link>
                    </td>
                    <td className={`${td} tabular-nums`}>{r.approved_at?.slice(0, 10) ?? '—'}</td>
                    <td className={`${td} font-bold tabular-nums`}>{r.total}</td>
                    <td className={td}>{r.grade}</td>
                    <td className={td}>
                      <Badge tone={r.passed ? 'green' : 'red'}>{r.passed ? 'ناجح' : 'راسب'}</Badge>
                    </td>
                  </tr>
                ))}
              </Table>
            ) : (
              <Empty>لا نتائج معتمدة بعد.</Empty>
            )}
          </Card>

          {/* سجل الأعمال الأخيرة */}
          <Card title="سجل الأعمال الأخيرة" action={<Badge tone="gray">آخر {recentWork?.length ?? 0}</Badge>}>
            {recentWork?.length ? (
              <Table head={['التاريخ', 'النوع', 'المقدار', 'الموضع', 'الحلقة', 'ملاحظة']}>
                {recentWork.map((w) => {
                  const k = WORK_KIND[w.kind] ?? { label: w.kind, tone: 'navy' as const };
                  return (
                    <tr key={w.id}>
                      <td className={`${td} tabular-nums`}>{w.work_date}</td>
                      <td className={td}>
                        <Badge tone={k.tone}>{k.label}</Badge>
                      </td>
                      <td className={`${td} font-bold`}>{formatQuarters(w.quarters)}</td>
                      <td className={`${td} text-sm`}>{formatRange(w.start_idx, w.end_idx) ?? '—'}</td>
                      <td className={td}>{(w.circles as unknown as { name: string } | null)?.name ?? '—'}</td>
                      <td className={`${td} text-ink-muted`}>{w.note ?? '—'}</td>
                    </tr>
                  );
                })}
              </Table>
            ) : (
              <Empty>لا أعمال مسجَّلة بعد.</Empty>
            )}
          </Card>

          <Card title={`حضور ${attMonth.label}`} action={<Badge tone="gray">{attRows?.length ?? 0} يوماً مرصوداً</Badge>}>
            <div className="mb-4">
              <MonthBar month={attMonth} base={`/students/${id}`} keep={{}} />
            </div>
            {attRows?.length ? (
              <Table head={['التاريخ', 'الحلقة', 'الحالة', 'ملاحظة']}>
                {attRows.map((a) => {
                  const t = ATT[a.status] ?? { label: a.status, tone: 'gray' as const };
                  return (
                    <tr key={a.id}>
                      <td className={`${td} tabular-nums`}>{a.work_date}</td>
                      <td className={td}>{(a.circles as unknown as { name: string } | null)?.name ?? '—'}</td>
                      <td className={td}>
                        <Badge tone={t.tone}>{t.label}</Badge>
                      </td>
                      <td className={`${td} text-ink-muted`}>{a.note ?? '—'}</td>
                    </tr>
                  );
                })}
              </Table>
            ) : (
              <Empty>لا حضور مرصود في هذا الشهر.</Empty>
            )}
          </Card>

          <Card title="التسجيل في الحلقات">
            {enrollments?.length ? (
              <Table head={['الحلقة', 'من', 'إلى', 'الحالة', '']}>
                {enrollments.map((e) => {
                  const c = e.circles as unknown as { id: string; name: string; type: string } | null;
                  return (
                    <tr key={e.id}>
                      <td className={td}>
                        {c ? (
                          <Link href={`/circles/${c.id}`} className="font-bold text-primary-container hover:underline">
                            {c.name}
                          </Link>
                        ) : (
                          '—'
                        )}
                      </td>
                      <td className={`${td} tabular-nums`}>{e.start_date}</td>
                      <td className={`${td} tabular-nums`}>{e.end_date ?? '—'}</td>
                      <td className={td}>
                        <Badge tone={e.status === 'active' ? 'green' : 'gray'}>{e.status === 'active' ? 'قائم' : e.status === 'ended' ? 'منتهٍ' : 'منقول'}</Badge>
                      </td>
                      <td className={td}>{e.status === 'active' && can(me, 'enrollments.manage', centerId) ? <EndEnrollment enrollmentId={e.id} version={e.version} /> : null}</td>
                    </tr>
                  );
                })}
              </Table>
            ) : (
              <Empty>غير مسجَّل في أي حلقة.</Empty>
            )}
            {can(me, 'enrollments.manage', centerId) && student.status === 'active' ? (
              <div className="mt-4">
                <EnrollInCircle studentId={id} circles={circleOptions} />
              </div>
            ) : null}
          </Card>
        </div>

        <aside className="space-y-6">
          {/* خطة الحفظ: نقطة البداية والاتجاه قبل أول إتمام (D78) */}
          {can(me, 'plans.manage', centerId) && done.size === 0 ? (
            <Card title="خطة الحفظ">
              <MemorizationPlanForm studentId={id} startJuz={p?.start_juz ?? 1} direction={p?.direction ?? 'asc'} />
            </Card>
          ) : null}
          {/* استحقاق الإتمام */}
          {p?.juz_completion_pending ? (
            <section className="relative overflow-hidden rounded-2xl bg-navy-gradient p-5 text-white shadow-lift">
              <span className="inline-flex h-7 items-center rounded-full bg-gold/20 px-3 text-xs font-bold text-gold-300">استحقاق رسمي</span>
              <h3 className="mt-3 text-xl font-extrabold">بلغ حد الجزء {p.current_juz}</h3>
              <p className="mt-2 text-sm text-white/75">يؤكد المعلم إتمام الجزء من شاشة الحلقة اليومية، ويحدد ما يُرحَّل من الفائض إلى الجزء التالي.</p>
              {activeCircles[0] ? (
                <Link href={`/circles/${activeCircles[0].id}/day`} className="mt-4 inline-flex h-11 items-center gap-2 rounded-xl border border-gold/40 bg-gold-gradient px-5 text-sm font-bold text-navy-900">
                  فتح شاشة الحلقة
                </Link>
              ) : null}
            </section>
          ) : null}

          <Card title="أولياء الأمور">
            {guardians?.length ? (
              <ul className="mb-3 divide-y divide-line-soft text-sm">
                {guardians.map((g) => {
                  const gp = g.profiles as unknown as { full_name: string; phone: string | null } | null;
                  return (
                    <li key={g.guardian_id} className="flex flex-wrap items-center justify-between gap-2 py-2.5">
                      <span>
                        <span className="font-bold text-primary-container">{gp?.full_name ?? '—'}</span>
                        <span dir="ltr" className="ms-2 font-mono text-xs text-ink-muted">
                          {gp?.phone}
                        </span>{' '}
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

          {progress?.open_assignments.length ? (
            <Card title="الواجبات المفتوحة" action={<Badge tone="gold">{progress.open_assignments.length}</Badge>}>
              <ul className="space-y-2.5 text-sm">
                {progress.open_assignments.map((a) => (
                  <li key={a.id} className="rounded-xl border border-warn-bd bg-warn-bg p-3">
                    <div className="font-bold text-warn-fg">
                      {formatQuarters(a.quarters)} <span className="text-xs font-normal tabular-nums text-ink-muted">· {a.work_date}</span>
                    </div>
                    {a.note ? <p className="mt-0.5 text-ink-muted">{a.note}</p> : null}
                  </li>
                ))}
              </ul>
            </Card>
          ) : null}

          {canManage || profile.username ? (
            <Card title="إدارة الحساب">
              {canManage ? <StatusForm studentId={id} status={student.status} version={student.version} /> : null}
              {profile.username ? (
                <div className={canManage ? 'mt-4 border-t border-line-soft pt-4' : ''}>
                  <AccountActions userId={profile.id} login={profile.username} active={profile.active} canReset canToggle={can(me, 'users.disable', centerId)} />
                </div>
              ) : null}
            </Card>
          ) : null}
        </aside>
      </div>
    </div>
  );
}
