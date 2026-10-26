import Link from 'next/link';
import { Icon } from '@/components/icons';
import { Badge, btnGold, btnGhost, Card, Empty } from '@/components/ui';
import { EXAM_KIND_AR, EXAM_STATUS } from '@/lib/labels';
import { can } from '@/lib/me';
import { formatQuarters } from '@/lib/quarters';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { ROLE_LABELS_AR } from '@/lib/gate';

type Session = Awaited<ReturnType<typeof requireSession>>;
type Supabase = Session['supabase'];

/** عدّ سريع: الأرقام تأتي من RLS، فكل مستخدم يرى أرقام ما يحق له فقط */
async function count(supabase: Supabase, table: string, filter?: (q: any) => any) {
  let q = supabase.from(table).select('*', { count: 'exact', head: true });
  if (filter) q = filter(q);
  const { count: n, error } = await q;
  if (error) throw new Error(`${table}: ${error.message}`);
  return n ?? 0;
}

const today = () => new Date();
const gregorian = (d: Date) => d.toLocaleDateString('ar-EG', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' });
const hijri = (d: Date) => d.toLocaleDateString('ar-SA-u-ca-islamic-umalqura', { day: 'numeric', month: 'long', year: 'numeric' });
const isoDow = (d: Date) => ((d.getUTCDay() + 6) % 7) + 1;
const isoDate = (d: Date) => d.toISOString().slice(0, 10);

function Hero({ name, roles, actions }: { name: string; roles: string; actions: { href: string; label: string; primary?: boolean }[] }) {
  const d = today();
  return (
    <section className="navy-surface relative overflow-hidden rounded-3xl p-6 text-white shadow-lift sm:p-8">
      <div className="pointer-events-none absolute -left-10 -top-10 h-48 w-48 rounded-full bg-gold/20 blur-3xl" aria-hidden="true" />
      <p className="text-sm text-gold-300">{gregorian(d)} · {hijri(d)}</p>
      <h1 className="mt-2 font-display text-3xl font-bold leading-snug sm:text-4xl">السلام عليكم ورحمة الله، {name}</h1>
      <p className="mt-1 text-sm text-white/75">{roles}</p>
      {actions.length ? (
        <div className="mt-5 flex flex-wrap gap-2">
          {actions.map((a) => (
            <Link key={a.href + a.label} href={a.href} className={a.primary ? btnGold : 'inline-flex items-center gap-2 rounded-xl border border-white/30 px-4 py-2.5 text-sm font-bold text-white transition hover:bg-white/10'}>
              {a.label}
            </Link>
          ))}
        </div>
      ) : null}
    </section>
  );
}

function Kpi({ label, value, href, icon }: { label: string; value: number; href: string; icon: keyof typeof Icon }) {
  return (
    <Link href={href} className="group flex items-center gap-4 rounded-2xl border border-navy-100/70 bg-white p-4 shadow-card transition hover:-translate-y-0.5 hover:border-gold hover:shadow-lift">
      <span className="flex h-12 w-12 shrink-0 items-center justify-center rounded-xl bg-navy-50 text-navy transition group-hover:bg-gold-gradient group-hover:text-navy-900">{Icon[icon]('h-6 w-6')}</span>
      <span className="min-w-0">
        <span className="block text-3xl font-extrabold tabular-nums leading-none text-navy">{value}</span>
        <span className="mt-1 block text-sm text-slate-600">{label}</span>
      </span>
    </Link>
  );
}

function Stat({ label, value, hint, tone = 'navy' }: { label: string; value: string | number; hint?: string; tone?: 'navy' | 'gold' | 'green' | 'red' }) {
  const color = { navy: 'text-navy', gold: 'text-gold-600', green: 'text-emerald-700', red: 'text-red-700' }[tone];
  return (
    <div className="rounded-xl bg-navy-50/60 px-4 py-3">
      <div className={`text-2xl font-extrabold tabular-nums ${color}`}>{value}</div>
      <div className="text-sm font-semibold text-navy-700">{label}</div>
      {hint ? <div className="text-xs text-slate-500">{hint}</div> : null}
    </div>
  );
}

export default async function Home() {
  const session = await requireSession();
  const { me } = session;
  const isStaff = me.global_roles.length > 0 || me.memberships.length > 0;
  const roles = [...new Set([...me.global_roles, ...me.memberships.map((m) => m.role)])].map((r) => ROLE_LABELS_AR[r] ?? r).join('، ') || 'طالب أو ولي أمر';
  return isStaff ? <StaffDashboard session={session} roles={roles} /> : <FamilyDashboard session={session} />;
}

async function StaffDashboard({ session, roles }: { session: Session; roles: string }) {
  const { supabase, me } = session;
  const d = today();
  const dow = isoDow(d);
  const dateIso = isoDate(d);
  const isTeacher = me.memberships.some((m) => m.role === 'teacher');

  const [centers, circles, students, teachers, enrollments, scheduledToday, attendedToday, workToday, examsScheduled, examsScoring, examsScored, pendingJuz] = await checkedAll([
    count(supabase, 'centers', (q) => q.eq('active', true)),
    count(supabase, 'circles', (q) => q.eq('active', true)),
    count(supabase, 'students', (q) => q.eq('status', 'active')),
    count(supabase, 'center_memberships', (q) => q.eq('role', 'teacher').eq('active', true)),
    count(supabase, 'enrollments', (q) => q.eq('status', 'active')),
    count(supabase, 'circle_schedule_slots', (q) => q.eq('weekday', dow).is('valid_to', null)),
    count(supabase, 'teacher_attendance', (q) => q.eq('work_date', dateIso).in('status', ['present', 'excused'])),
    count(supabase, 'student_work', (q) => q.eq('work_date', dateIso).is('voided_at', null)),
    count(supabase, 'exams', (q) => q.eq('status', 'scheduled')),
    count(supabase, 'exams', (q) => q.eq('status', 'scoring')),
    count(supabase, 'exams', (q) => q.eq('status', 'scored')),
    count(supabase, 'student_progress', (q) => q.eq('juz_completion_pending', true)),
  ]);

  const [{ data: recentExams }, { data: recentStudents }, { data: perCenterRaw }] = await checkedAll([
    supabase.from('exams').select('id, title, kind, status').order('created_at', { ascending: false }).limit(5),
    supabase.from('students').select('id, joined_at, profiles!students_profile_id_fkey(full_name), centers(name)').order('created_at', { ascending: false }).limit(5),
    supabase.from('centers').select('id, name').eq('active', true).order('name').limit(8),
  ]);

  // توزيع الطلاب على المراكز (حتى 8 مراكز)
  const perCenter = await Promise.all(
    (perCenterRaw ?? []).map(async (c) => ({ id: c.id, name: c.name, n: await count(supabase, 'students', (q) => q.eq('home_center_id', c.id).eq('status', 'active')) })),
  );
  const maxN = Math.max(1, ...perCenter.map((c) => c.n));

  const actions: { href: string; label: string; primary?: boolean }[] = [];
  if (isTeacher) actions.push({ href: '/today', label: 'ابدأ يومي', primary: true });
  if (can(me, 'users.create_student')) actions.push({ href: '/students', label: 'إضافة طالب', primary: !isTeacher });
  if (can(me, 'exams.create')) actions.push({ href: '/exams', label: 'اختبار جديد' });
  if (can(me, 'circles.manage')) actions.push({ href: '/circles', label: 'إدارة الحلقات' });

  const needAction = examsScoring + examsScored + pendingJuz;

  return (
    <div className="space-y-6">
      <Hero name={me.profile.full_name} roles={roles} actions={actions} />

      <div className="grid grid-cols-2 gap-3 xl:grid-cols-4">
        {can(me, 'centers.read') ? <Kpi label="المراكز النشطة" value={centers} href="/centers" icon="structure" /> : null}
        <Kpi label="الحلقات والدورات" value={circles} href="/circles" icon="book" />
        <Kpi label="الطلاب النشطون" value={students} href="/students" icon="students" />
        {can(me, 'staff.read') ? <Kpi label="المعلمون" value={teachers} href="/staff" icon="staff" /> : null}
      </div>

      <div className="grid gap-6 lg:grid-cols-3">
        <Card title="اليوم" accent className="lg:col-span-2">
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
            <Stat label="حلقات منعقدة اليوم" value={scheduledToday} hint="حسب جداول الحلقات" />
            <Stat label="معلمون أقرّوا حضورهم" value={attendedToday} tone="green" />
            <Stat label="أعمال طلاب سُجّلت" value={workToday} tone="gold" />
          </div>
          <div className="mt-4 flex flex-wrap gap-2">
            {isTeacher ? (
              <Link href="/today" className={btnGold}>
                {Icon.today('h-4 w-4')} تسجيل حضوري وأعمال اليوم
              </Link>
            ) : null}
            {can(me, 'teacher_attendance.read') ? (
              <Link href="/attendance" className={btnGhost}>
                {Icon.clock('h-4 w-4')} حضور المعلمين
              </Link>
            ) : null}
            <Link href="/circles" className={btnGhost}>
              {Icon.book('h-4 w-4')} الحلقات
            </Link>
          </div>
        </Card>

        <Card title="يحتاج متابعتك" accent>
          {needAction + examsScheduled > 0 ? (
            <ul className="space-y-2.5 text-sm">
              {examsScoring > 0 ? (
                <li className="flex items-center justify-between gap-2">
                  <span>اختبارات قيد الرصد</span>
                  <Link href="/exams" className="font-extrabold text-gold-600 hover:underline">{examsScoring}</Link>
                </li>
              ) : null}
              {examsScored > 0 ? (
                <li className="flex items-center justify-between gap-2">
                  <span>نتائج بانتظار الاعتماد</span>
                  <Link href="/exams" className="font-extrabold text-gold-600 hover:underline">{examsScored}</Link>
                </li>
              ) : null}
              {examsScheduled > 0 ? (
                <li className="flex items-center justify-between gap-2">
                  <span>اختبارات مجدولة</span>
                  <Link href="/exams" className="font-extrabold text-navy hover:underline">{examsScheduled}</Link>
                </li>
              ) : null}
              {pendingJuz > 0 ? (
                <li className="flex items-center justify-between gap-2">
                  <span>طلاب بلغوا حد الجزء ويحتاجون تأكيد الإتمام</span>
                  <span className="font-extrabold text-gold-600">{pendingJuz}</span>
                </li>
              ) : null}
            </ul>
          ) : (
            <p className="flex items-center gap-2 rounded-xl bg-emerald-50 px-3 py-4 text-sm text-emerald-800">لا شيء معلَّق الآن. بارك الله في جهودكم.</p>
          )}
        </Card>
      </div>

      <div className="grid gap-6 lg:grid-cols-3">
        <Card title="الطلاب حسب المركز" className="lg:col-span-1">
          {perCenter.length ? (
            <ul className="space-y-3">
              {perCenter.map((c) => (
                <li key={c.id}>
                  <div className="mb-1 flex justify-between text-sm">
                    <span className="truncate font-semibold text-navy-700">{c.name}</span>
                    <span className="tabular-nums font-extrabold text-navy">{c.n}</span>
                  </div>
                  <div className="h-2 overflow-hidden rounded-full bg-navy-50">
                    <div className="h-full rounded-full bg-gold-gradient" style={{ width: `${Math.round((c.n / maxN) * 100)}%` }} />
                  </div>
                </li>
              ))}
              <li className="border-t border-navy-50 pt-2 text-xs text-slate-500">إجمالي التسجيلات القائمة في الحلقات: {enrollments}</li>
            </ul>
          ) : (
            <Empty>لا مراكز بعد.</Empty>
          )}
        </Card>

        <Card title="آخر الاختبارات">
          {recentExams?.length ? (
            <ul className="divide-y divide-navy-50">
              {recentExams.map((e) => {
                const st = EXAM_STATUS[e.status]!;
                return (
                  <li key={e.id} className="flex items-center justify-between gap-2 py-2.5 text-sm">
                    <Link href={`/exams/${e.id}`} className="min-w-0 truncate font-semibold text-navy hover:underline">
                      {e.title}
                      <span className="ms-2 text-xs font-normal text-slate-500">{EXAM_KIND_AR[e.kind] ?? e.kind}</span>
                    </Link>
                    <Badge tone={st.tone}>{st.label}</Badge>
                  </li>
                );
              })}
            </ul>
          ) : (
            <Empty>لا اختبارات بعد.</Empty>
          )}
        </Card>

        <Card title="آخر الطلاب المضافين">
          {recentStudents?.length ? (
            <ul className="divide-y divide-navy-50">
              {recentStudents.map((s) => (
                <li key={s.id} className="flex items-center justify-between gap-2 py-2.5 text-sm">
                  <Link href={`/students/${s.id}`} className="min-w-0 truncate font-semibold text-navy hover:underline">
                    {(s.profiles as unknown as { full_name: string } | null)?.full_name}
                  </Link>
                  <span className="shrink-0 text-xs text-slate-500">{(s.centers as unknown as { name: string } | null)?.name}</span>
                </li>
              ))}
            </ul>
          ) : (
            <Empty>لا طلاب بعد.</Empty>
          )}
        </Card>
      </div>
    </div>
  );
}

interface Progress {
  progress: { current_juz: number; quarters_in_current_juz: number; juz_limit_quarters: number; total_new_quarters: number; total_review_quarters: number } | null;
  open_assignments: { id: string; quarters: number; note: string | null }[];
}

async function FamilyDashboard({ session }: { session: Session }) {
  const { supabase, me } = session;
  const [{ data: kids }, { data: results }] = await checkedAll([
    supabase.from('students').select('id, profiles!students_profile_id_fkey(full_name)').limit(10),
    supabase.from('exam_results').select('exam_id, total, grade, passed, exams(title), students(profiles!students_profile_id_fkey(full_name))').order('created_at', { ascending: false }).limit(5),
  ]);

  const progress = await Promise.all(
    (kids ?? []).map(async (k) => {
      const { data } = await supabase.rpc('get_student_progress', { p_student: k.id });
      return { id: k.id, name: (k.profiles as unknown as { full_name: string } | null)?.full_name ?? '—', p: (data ?? null) as Progress | null };
    }),
  );

  return (
    <div className="space-y-6">
      <Hero name={me.profile.full_name} roles="متابعة الحفظ والاختبارات" actions={[{ href: '/exams', label: 'نتائج الاختبارات', primary: true }]} />
      {progress.length ? (
        <div className="grid gap-4 md:grid-cols-2">
          {progress.map((k) => {
            const p = k.p?.progress;
            const pct = p ? Math.min(100, Math.round((p.quarters_in_current_juz / p.juz_limit_quarters) * 100)) : 0;
            return (
              <Card key={k.id} title={k.name} accent>
                {p ? (
                  <div className="space-y-3 text-sm">
                    <div>
                      <div className="mb-1 flex justify-between">
                        <span className="font-semibold text-navy-700">الجزء {p.current_juz}</span>
                        <span className="tabular-nums text-slate-600">{formatQuarters(p.quarters_in_current_juz)} من {formatQuarters(p.juz_limit_quarters)}</span>
                      </div>
                      <div className="h-2.5 overflow-hidden rounded-full bg-navy-50" role="progressbar" aria-valuenow={pct} aria-valuemin={0} aria-valuemax={100}>
                        <div className="h-full rounded-full bg-gold-gradient" style={{ width: `${pct}%` }} />
                      </div>
                    </div>
                    <div className="grid grid-cols-2 gap-2">
                      <Stat label="إجمالي الحفظ" value={formatQuarters(p.total_new_quarters)} tone="green" />
                      <Stat label="إجمالي المراجعة" value={formatQuarters(p.total_review_quarters)} />
                    </div>
                    {k.p!.open_assignments.length ? <p className="text-xs text-gold-700">واجبات مفتوحة: {k.p!.open_assignments.length}</p> : null}
                    <Link href={`/students/${k.id}`} className="text-sm font-bold text-navy hover:underline">تفاصيل التقدم</Link>
                  </div>
                ) : (
                  <p className="text-sm text-slate-500">لا أعمال مسجَّلة بعد.</p>
                )}
              </Card>
            );
          })}
        </div>
      ) : null}
      <Card title="آخر النتائج المعتمدة">
        {results?.length ? (
          <ul className="divide-y divide-navy-50">
            {results.map((r, i) => (
              <li key={i} className="flex flex-wrap items-center justify-between gap-2 py-2.5 text-sm">
                <span className="font-semibold text-navy">
                  {(r.exams as unknown as { title: string } | null)?.title}
                  <span className="ms-2 text-xs font-normal text-slate-500">{(r.students as unknown as { profiles: { full_name: string } | null } | null)?.profiles?.full_name}</span>
                </span>
                <span className="flex items-center gap-2">
                  <span className="tabular-nums font-extrabold text-navy">{r.total}</span> {r.grade}
                  <Badge tone={r.passed ? 'green' : 'red'}>{r.passed ? 'ناجح' : 'راسب'}</Badge>
                </span>
              </li>
            ))}
          </ul>
        ) : (
          <Empty>لا نتائج معتمدة بعد.</Empty>
        )}
      </Card>
    </div>
  );
}
