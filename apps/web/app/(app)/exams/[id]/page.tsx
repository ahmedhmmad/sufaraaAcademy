import Link from 'next/link';
import { notFound } from 'next/navigation';
import { ResultsImport, type ResultsImportJob } from '@/components/ResultsImport';
import { Badge, Card, Empty, Meter, PageHeader, Table, td } from '@/components/ui';
import { EntityHero, Kpi, Section, TabBar } from '@/components/PageKit';
import { EXAM_KIND_AR, EXAM_STATUS } from '@/lib/labels';
import { hasPenalties } from '@/lib/course-exam-items';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import type { CommitteeStaff } from '@/lib/course-committee';
import { CandidatesEditor } from './CandidatesEditor';
import { CommitteeEditor } from './CommitteeEditor';
import { ExamActions } from './ExamActions';
import { ItemsEditor } from './ItemsEditor';
import { RequestExamCertificates } from './RequestExamCertificates';
import { ProgramScoringSheet, ScoringSheet, type SheetRow, type Snapshot } from './ScoringSheet';

interface Exam {
  id: string;
  title: string;
  kind: string;
  status: string;
  version: number;
  scheduled_at: string | null;
  examiner_id: string;
  circle_id: string | null;
  course_id: string | null;
  external_examiners: string[];
  approved_at: string | null;
  center_id: string;
  template_snapshot: Snapshot & { name: string; version: number };
}

const fmt = (iso: string | null) => (iso ? new Date(iso).toLocaleString('ar-EG', { dateStyle: 'medium', timeStyle: 'short' }) : '—');

/** صفحة الاختبار (إعادة هيكلة بطلب المالك، spec/32): ترويسة، ومسار المراحل بالخطوة التالية، ومؤشرات الرصد والنجاح، وتبويبات. */
export default async function ExamPage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ tab?: string }> }) {
  const { id } = await params;
  const { tab: tabParam } = await searchParams;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();

  const { data: exam } = await supabase.from('exams').select('*').eq('id', id).maybeSingle().throwOnError();
  if (!exam) notFound();
  const e = exam as unknown as Exam;
  const st = EXAM_STATUS[e.status]!;

  // الطاقم: ورقة الرصد. وإلا (طالب/ولي أمر): نتائجه المعتمدة فقط
  const { data: sheet, error: sheetError } = await supabase.rpc('get_exam_scoring_sheet', { p_exam: id });
  if (sheetError && sheetError.message !== 'not_found') throw new Error(sheetError.message);

  if (!sheet) {
    const { data: mine, error } = await supabase
      .from('exam_results')
      .select('total, grade, passed, students(profiles!students_profile_id_fkey(full_name))')
      .eq('exam_id', id);
    if (error) throw new Error(error.message);
    return (
      <>
        <PageHeader title={e.title} subtitle={`${EXAM_KIND_AR[e.kind] ?? e.kind} · ${fmt(e.scheduled_at)}`} actions={<Link href="/exams" className="text-sm text-navy hover:underline">كل الاختبارات</Link>} />
        <Card title="النتيجة">
          {mine?.length ? (
            <Table head={['الطالب', 'الدرجة', 'التقدير', 'النتيجة']}>
              {mine.map((r, i) => (
                <tr key={i}>
                  <td className={td}>{(r.students as unknown as { profiles: { full_name: string } | null } | null)?.profiles?.full_name ?? '—'}</td>
                  <td className={`${td} tabular-nums`}>{r.total}</td>
                  <td className={td}>{r.grade}</td>
                  <td className={td}>
                    <Badge tone={r.passed ? 'green' : 'red'}>{r.passed ? 'ناجح' : 'راسب'}</Badge>
                  </td>
                </tr>
              ))}
            </Table>
          ) : (
            <Empty>لا نتيجة معتمدة.</Empty>
          )}
        </Card>
      </>
    );
  }

  const rows = (sheet as { rows: SheetRow[] }).rows;
  const { data: log } = await supabase.from('exam_reopen_log').select('id, reason, at').eq('exam_id', id).order('at', { ascending: false });
  const crit = e.template_snapshot.criteria;
  let examiners: { id: string; name: string }[] = [];
  const isCourse = e.kind.startsWith('course');
  const canReview = e.status === 'pending_approval' && can(me, 'exams.create', e.center_id);
  // spec/126: خطوة القسم لمشرف القسم أو الإدارة؛ والفرض في الخادم
  const departmentStep = me.global_roles.some((r) => ['admin', 'general_supervisor', 'secretary', 'academy_director', isCourse ? 'courses_supervisor' : 'hifz_supervisor'].includes(r));
  if (!isCourse && e.status === 'pending_approval' && can(me, 'exams.create', e.center_id)) {
    const { data: m } = await supabase.from('center_memberships').select('user_id, profiles(full_name)').eq('center_id', e.center_id).eq('active', true);
    examiners = (m ?? []).map((x) => ({ id: x.user_id, name: (x.profiles as unknown as { full_name: string } | null)?.full_name ?? '—' }));
  }
  // منشئ اختبار الدورة يعدّله ويلغيه حتى يبدأ الرصد (D296)؛ والفرض في الخادم
  const owner = isCourse && ['pending_approval', 'draft', 'scheduled'].includes(e.status) && (exam as { created_by: string | null }).created_by === me.profile.id;
  let centerStudents: { id: string; name: string }[] = [];
  if (isCourse && e.circle_id && ['draft', 'scheduled'].includes(e.status) && (owner || can(me, 'exams.create', e.center_id))) {
    // طلاب الدورة، ومنهم المنضم من مركز آخر
    const { data: en } = await supabase.from('enrollments').select('student_id, students(profiles!students_profile_id_fkey(full_name))').eq('circle_id', e.circle_id).eq('status', 'active');
    centerStudents = (en ?? [])
      .map((x) => ({ id: x.student_id as string, name: (x.students as unknown as { profiles: { full_name: string } | null } | null)?.profiles?.full_name ?? '—' }))
      .sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  } else if (['draft', 'scheduled'].includes(e.status) && can(me, 'exams.create', e.center_id)) {
    const { data: st } = await supabase.from('students').select('id, profiles!students_profile_id_fkey(full_name)').eq('home_center_id', e.center_id).eq('status', 'active');
    centerStudents = (st ?? [])
      .map((s) => ({ id: s.id as string, name: (s.profiles as unknown as { full_name: string } | null)?.full_name ?? '—' }))
      .sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  }
  // اختبار البرنامج بلجنة (spec/107): البرنامج التالي لكل طالب، وأعضاء اللجنة
  const isProgram = e.kind === 'program_final';
  const nextProgram: Record<string, string> = {};
  let committee: string[] = [];
  let programLabel = '';
  if (isProgram) {
    const [{ data: cands }, { data: comm }, { data: progs }] = await Promise.all([
      supabase.from('exam_candidates').select('student_id, next_program').eq('exam_id', id),
      supabase.from('exam_committee').select('profiles(full_name)').eq('exam_id', id),
      supabase.from('hifz_programs').select('code, name'),
    ]);
    const pname = new Map((progs ?? []).map((p) => [p.code as string, p.name as string]));
    for (const c of cands ?? []) nextProgram[c.student_id as string] = pname.get(c.next_program as string) ?? (c.next_program as string) ?? '—';
    committee = (comm ?? []).map((m) => (m.profiles as unknown as { full_name: string } | null)?.full_name ?? '—');
    programLabel = pname.get((exam as unknown as { program: string }).program) ?? '';
  }
  // اختبار الدورة (spec/119): لجنته، وتُعدَّل قبل بدء الرصد
  let courseMembers: { user_id: string; name: string }[] = [];
  let committeeStaff: CommitteeStaff[] = [];
  if (isCourse && e.circle_id) {
    const mayEdit =
      (['pending_approval', 'draft', 'scheduled'].includes(e.status) && can(me, 'exams.create', e.center_id)) ||
      owner;
    const [{ data: comm }, { data: staff }] = await Promise.all([
      supabase.rpc('exam_committee_names', { p_exam: id }),
      mayEdit ? supabase.rpc('course_exam_staff', { p_circle: e.circle_id }) : Promise.resolve({ data: [] }),
    ]);
    courseMembers = (comm ?? []) as typeof courseMembers;
    committeeStaff = (staff ?? []) as CommitteeStaff[];
  }
  const committeeNames = [...courseMembers.map((m) => m.name), ...(e.external_examiners ?? [])];
  const { data: importJobs } =await supabase.from('import_jobs').select('id, row_count, status, created_at').eq('target_id', id).order('created_at', { ascending: false });
  const passed = rows.filter((r) => r.result?.passed).map((r) => ({ id: r.student_id, name: r.name }));
  // نهائي الدورة: شهاداته طُلبت عند الاعتماد، ويبقى هنا من تعذّر طلبها له
  let unrequested = passed;
  if (e.kind === 'course_final' && e.status === 'approved') {
    const { data: certs } = await supabase.from('certificates').select('student_id').eq('related_entity_id', e.course_id ?? e.id).not('status', 'in', '(revoked,rejected)');
    const has = new Set((certs ?? []).map((c) => c.student_id as string));
    unrequested = passed.filter((p) => !has.has(p.id));
  }
  const canRequest = e.status === 'approved' && ['juz_test', 'khatm', 'course_final'].includes(e.kind) && can(me, 'certificates.request', e.center_id) && unrequested.length > 0;

  const scored = rows.filter((r) => r.result);
  // كشف ورقي بلا درجات (spec/117): المتوسط من ذوي الدرجات وحدهم
  const marked = scored.filter((r) => r.result!.total !== null);
  const avg = marked.length ? Math.round((marked.reduce((s, r) => s + Number(r.result!.total), 0) / marked.length) * 10) / 10 : null;
  const passPct = scored.length ? Math.round((passed.length / scored.length) * 100) : null;
  const { data: centerRow } = await supabase.from('centers').select('name').eq('id', e.center_id).maybeSingle();

  // المراحل بالترتيب، وما المطلوب في كل منها (BR-3.1، D93)
  const STAGES: [string, string, string][] = isProgram
    ? [
        ['scoring', 'الرصد', 'أي عضو في اللجنة يدخل الدرجات'],
        ['scored', 'اعتماد المشرف', 'قائمة الناجحين عند مشرف المركز'],
        ['pending_department', 'مدير القسم', 'اعتماد مشرف التحفيظ'],
        ['approved', 'معتمد', 'النتائج ظاهرة للطلاب وأوليائهم'],
      ]
    : [
    ...(isCourse && e.status !== 'draft' && e.status !== 'pending_approval' ? [] : [['draft', 'الإعداد', 'تحديد المختبَرين والموعد'] as [string, string, string]]),
    ['scheduled', isCourse ? 'جاهز' : 'مجدول', isCourse ? 'اللجنة والبنود تُعدَّل حتى يبدأ الرصد' : 'بانتظار موعد الاختبار'],
    ['scoring', 'الرصد', 'إدخال درجات كل مختبَر'],
    ['scored', 'المراجعة', 'اعتماد النتائج من مشرف المركز'],
    ['pending_department', 'مدير القسم', isCourse ? 'اعتماد مشرف الدورات' : 'اعتماد مشرف التحفيظ'],
    ['approved', 'معتمد', e.kind === 'course_final' ? 'النتائج ظاهرة، وشهادات الناجحين مطلوبة' : 'النتائج ظاهرة للطلاب وأوليائهم'],
  ];
  const stageKey = e.status === 'pending_approval' ? 'draft' : e.status === 'reopened' ? 'scoring' : e.status;
  const stageIdx = STAGES.findIndex(([k]) => k === stageKey);

  const tabs = [
    ['scoring', `الرصد (${rows.length})`],
    ...(centerStudents.length ? [['candidates', 'المختبَرون']] : []),
    ...(canRequest ? [['certificates', `شهادات الناجحين (${unrequested.length})`]] : []),
    ['details', 'المعايير والسجل'],
  ] as [string, string][];
  const tab = tabs.some(([k]) => k === tabParam) ? (tabParam as string) : 'scoring';

  return (
    <div className="space-y-6">
      <EntityHero
        back={{ href: '/exams', label: 'كل الاختبارات' }}
        title={e.title}
        meta={
          <>
            <span>{EXAM_KIND_AR[e.kind] ?? e.kind}</span>
            {centerRow?.name ? <Link href={`/centers/${e.center_id}`} className="hover:underline">{centerRow.name}</Link> : null}
            {isProgram ? (
              <>
                <span>البرنامج: {programLabel || '—'}</span>
                <span>اللجنة: {committee.join('، ') || '—'}</span>
              </>
            ) : (
              <>
                <span>الموعد: {fmt(e.scheduled_at)}</span>
                {committeeNames.length ? <span>اللجنة: {committeeNames.join('، ')}</span> : null}
              </>
            )}
            {e.template_snapshot.scheme ? <span>الدرجة: {crit.items.length > 1 ? crit.items.map((i) => `${i.label} ${i.max}`).join('، ') : 'من 100'}</span> : <span>القالب: {e.template_snapshot.name}</span>}
          </>
        }
        badges={<Badge tone={st.tone}>{st.label}</Badge>}
      />

      {/* أين وصل الاختبار، وما الخطوة التالية */}
      <section className="rounded-2xl border border-line bg-white p-5 shadow-card">
        {e.status === 'cancelled' ? (
          <p className="text-sm font-bold text-bad-fg">الاختبار ملغى.</p>
        ) : (
          <ol className={`grid gap-2 ${isProgram ? 'grid-cols-3' : 'grid-cols-5'}`}>
            {STAGES.map(([k, label, hint], i) => {
              const done = i < stageIdx;
              const now = i === stageIdx;
              return (
                <li key={k} className="text-center">
                  <div className={`mx-auto flex h-9 w-9 items-center justify-center rounded-full text-sm font-extrabold ${done ? 'bg-navy text-gold-300' : now ? 'bg-gold-gradient text-navy-900 ring-4 ring-gold/25' : 'border border-line bg-navy-50 text-ink-muted'}`}>
                    {done ? '✓' : i + 1}
                  </div>
                  <div className={`mt-1.5 text-xs font-extrabold ${now ? 'text-navy' : 'text-ink-muted'}`}>{label}</div>
                  <div className="hidden text-[11px] text-ink-muted md:block">{hint}</div>
                </li>
              );
            })}
          </ol>
        )}
        {e.status === 'pending_approval' ? <p className="mt-3 text-sm font-bold text-gold-700">بانتظار اعتماد المشرف لإنشاء الاختبار.</p> : null}
        <div className="mt-4 flex flex-wrap items-center justify-end gap-2 border-t border-line pt-4">
          {isProgram && e.status !== 'pending_department' ? null : <ExamActions cancellable={isCourse && (owner || can(me, 'exams.create', e.center_id))} departmentStep={departmentStep} returnable={!isProgram} examId={e.id} status={e.status} version={e.version} scheduledAt={e.scheduled_at} examiners={examiners} examinerId={e.examiner_id} canReview={canReview} />}
        </div>
        {committeeStaff.length ? (
          <div className="mt-4 flex flex-wrap items-start gap-3 border-t border-line pt-4">
            <ItemsEditor key={`items-${e.version}`} examId={e.id} version={e.version} current={crit.items} />
            <CommitteeEditor key={e.version} examId={e.id} version={e.version} staff={committeeStaff} selected={courseMembers.map((m) => m.user_id)} external={e.external_examiners ?? []} />
          </div>
        ) : null}
      </section>

      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <Kpi label="المختبَرون" value={rows.length} unit="طالب" hint={`رُصد منهم ${scored.length}`} icon="students" accent="navy">
          <div className="mt-3">
            <Meter value={scored.length} max={rows.length || 1} label="تقدم الرصد" />
          </div>
        </Kpi>
        <Kpi label="الناجحون" value={passed.length} unit={scored.length ? `من ${scored.length}` : undefined} hint={`درجة النجاح ${crit.pass_mark}`} icon="check" accent="green" />
        <Kpi label="نسبة النجاح" value={passPct === null ? '—' : `${passPct}%`} hint={scored.length ? 'من المرصودين' : 'لم يُرصد أحد بعد'} icon="chart" accent="gold" />
        <Kpi label="متوسط الدرجات" value={avg ?? '—'} unit={avg === null ? undefined : 'من 100'} hint={e.status === 'approved' ? `اعتُمد ${fmt(e.approved_at)}` : 'قبل الاعتماد'} icon="star" accent="info" />
      </div>

      <TabBar base={`/exams/${id}`} tabs={tabs} current={tab} label="أقسام الاختبار" />

      {tab === 'scoring' ? (
        <div className="space-y-4">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            {isProgram ? (
              <ProgramScoringSheet key={`${e.status}:${e.version}:${rows.map((r) => r.result?.version ?? 0).join('-')}`} examId={e.id} status={e.status} version={e.version} snapshot={e.template_snapshot} rows={rows} nextProgram={nextProgram} />
            ) : (
              <ScoringSheet key={`${e.status}:${rows.map((r) => r.result?.version ?? 0).join('-')}`} examId={e.id} status={e.status} snapshot={e.template_snapshot} rows={rows} />
            )}
          </div>
          {!isProgram && (e.status === 'scoring' || importJobs?.length) ? (
            <details className="rounded-2xl border border-line bg-white p-5 shadow-card" open={false}>
              <summary className="cursor-pointer text-sm font-bold text-navy">استيراد النتائج من Excel</summary>
              <div className="mt-4">
                <ResultsImport
                  editable={e.status === 'scoring'}
                  jobs={(importJobs ?? []) as ResultsImportJob[]}
                  template={{
                    kind: 'exam_results',
                    targetId: e.id,
                    title: e.title,
                    penalties: hasPenalties(crit),
                    columns: crit.items.map((i) => ({ key: i.key, label: i.label, max: i.max })),
                    students: rows.map((r) => ({ id: r.student_id, name: r.name })),
                  }}
                />
              </div>
            </details>
          ) : null}
        </div>
      ) : null}

      {tab === 'candidates' ? (
        <Section title="المختبَرون" subtitle="اختر طلاب المركز الذين يدخلون هذا الاختبار">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <CandidatesEditor key={e.version} examId={e.id} version={e.version} students={centerStudents} selected={rows.map((r) => r.student_id)} />
          </div>
        </Section>
      ) : null}

      {tab === 'certificates' ? (
        <Section title="شهادات الناجحين" subtitle="اطلب الشهادات للناجحين؛ تصدر بموافقة الإدارة">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <RequestExamCertificates examId={e.id} students={unrequested} />
          </div>
        </Section>
      ) : null}

      {tab === 'details' ? (
        <div className="grid gap-6 lg:grid-cols-2">
          <Section title="معايير التقييم" subtitle={e.template_snapshot.scheme ? e.template_snapshot.name : `من قالب «${e.template_snapshot.name}» الإصدار ${e.template_snapshot.version}`}>
            <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
              <ul className="divide-y divide-line text-sm">
                {crit.items.map((i) => (
                  <li key={i.key} className="flex justify-between py-2">
                    <span className="font-bold text-navy">{i.label}</span>
                    <span className="tabular-nums text-ink-muted">{e.template_snapshot.scheme ? '' : `الوزن ${i.weight} · `}من {i.max}</span>
                  </li>
                ))}
              </ul>
              <p className="mt-3 text-sm">
                <span className="font-bold text-gold-700">درجة النجاح : </span>
                <span className="font-bold text-navy">{crit.pass_mark}</span>
                {crit.penalties?.mistake ? <span className="ms-4 text-ink-muted">خصم الخطأ {crit.penalties.mistake}</span> : null}
                {crit.penalties?.hesitation ? <span className="ms-4 text-ink-muted">خصم التنبيه {crit.penalties.hesitation}</span> : null}
              </p>
            </div>
          </Section>
          <Section title="سجل إعادة الفتح">
            <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
              {log?.length ? (
                <ul className="space-y-2 text-sm">
                  {log.map((l) => (
                    <li key={l.id}>
                      <Badge tone="red">إعادة فتح</Badge> <span className="tabular-nums text-ink-muted">{fmt(l.at)}</span>: {l.reason}
                    </li>
                  ))}
                </ul>
              ) : (
                <Empty>لم يُعد فتح الاختبار.</Empty>
              )}
            </div>
          </Section>
        </div>
      ) : null}
    </div>
  );
}
