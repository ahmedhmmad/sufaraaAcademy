import { getTeachingKinds } from '@/lib/server/teaching-kinds';
import { CollapsibleList } from '@/components/CollapsibleList';
import { circleHref } from '@/lib/circle-href';
import { kindStripe } from '@/components/CircleKind';
import { UUID_RE } from '@/lib/uuid';
import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { EntityHero, Kpi, Section, TabBar } from '@/components/PageKit';
import { ResetPasswordButton } from '@/components/ResetPasswordButton';
import { StaffCreateForm } from '@/components/StaffCreateForm';
import { Badge, btnPrimary, Card, Empty, Meter } from '@/components/ui';
import { countryName } from '@/lib/countries';
import { getRoleTitles } from '@/lib/server/role-titles';
import { can } from '@/lib/me';
import { formatQuarters } from '@/lib/quarters';
import { requireSession } from '@/lib/server/session';
import { AppointSupervisor, type SupervisorOption } from './AppointSupervisor';
import { CenterEditForm } from './CenterEditForm';
import { RemoveFromCenter } from '@/components/StaffCircles';
import { MembershipEnd } from './MembershipEnd';
import { CoursesView } from '@/components/CoursesView';
import { courseView, splitCourses } from '@/lib/course-states';
import { loadCourseRows } from '@/lib/server/course-states';
import { lacksTeacher } from '@/lib/vacant-circle';

interface CircleMetric {
  circle_id: string;
  circle: string;
  type: string;
  students: number;
  active_students: number;
  new_quarters: number;
  review_quarters: number;
  att_base: number;
  att_present: number;
  juz_completed: number;
}

const TABS = [
  ['hifz', 'حلقات التحفيظ'],
  ['courses', 'الدورات'],
  ['staff', 'الطاقم'],
  ['info', 'بيانات المركز'],
] as const;
type Tab = (typeof TABS)[number][0];

const pct = (a: number, b: number) => (b > 0 ? Math.round((a / b) * 100) : null);

/**
 * صفحة المركز (إعادة هيكلة بطلب المالك، spec/32): ترويسة بهوية المركز، ثم أربعة مؤشرات للشهر الحالي بمعانٍ واضحة،
 * ثم تبويبات: الحلقات (بتقدّم كل حلقة هذا الشهر)، والطاقم (بإجراءات مفيدة)، وبيانات المركز للقراءة مع زر تعديل.
 * كل الروابط تبقى في نطاق المركز نفسه.
 */
export default async function CenterPage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ tab?: string; state?: string }> }) {
  const { id } = await params;
  const { tab: tabParam, state } = await searchParams;
  // الرابط القديم tab=circles يفتح حلقات التحفيظ (فُصلت الدورات في تبويب مستقل)
  const tab: Tab = TABS.some(([k]) => k === tabParam) ? (tabParam as Tab) : 'hifz';
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();
  const RT = await getRoleTitles(supabase);

  const { data: center } = await supabase.from('centers').select('*').eq('id', id).maybeSingle().throwOnError();
  if (!center) notFound();

  const [{ data: staff }, { data: circles }, { count: studentCount }, { data: teachers }] = await checkedAll([
    supabase.from('center_memberships').select('id, user_id, role, valid_from, amir_group_id, profiles(full_name, username, email, active)').eq('center_id', id).eq('active', true).order('role'),
    supabase.from('circles').select('id, name, type, active, sub_code, group_note').eq('center_id', id).is('archived_at', null).order('name'),
    supabase.from('students').select('id', { count: 'exact', head: true }).eq('home_center_id', id).eq('status', 'active'),
    supabase.from('circle_teachers').select('circle_id, kind, profiles(full_name)').is('valid_to', null),
  ]);
  const { data: metricsRaw } = await supabase.rpc('stats_metrics', { p_from: null, p_to: null, p_center: id });
  const metrics = new Map(((metricsRaw as { circles?: CircleMetric[] } | null)?.circles ?? []).map((m) => [m.circle_id, m]));
  const teacherOf = new Map((teachers ?? []).filter((t) => t.kind === 'main').map((t) => [t.circle_id as string, (t.profiles as unknown as { full_name: string } | null)?.full_name ?? null]));

  const all = [...metrics.values()];
  const sum = (k: keyof CircleMetric) => all.reduce((s, m) => s + (m[k] as number), 0);
  const attPct = pct(sum('att_present'), sum('att_base'));
  const month = new Date().toLocaleDateString('ar-EG', { month: 'long', year: 'numeric' });
  const activeCircles = (circles ?? []).filter((c) => c.active);
  const hifz = activeCircles.filter((c) => c.type === 'hifz');
  // spec/116: القائمة والمنتهية بتعريف القاعدة، والمنتهية تشمل المؤرشفة
  const centerCourses = (await loadCourseRows(supabase, me)).filter((c) => c.center_id === id);
  const byState = splitCourses(centerCourses);
  const courses = byState.running;

  const staffRoles: ('teacher' | 'center_supervisor' | 'staff')[] = [];
  if (can(me, 'users.create_staff', id)) staffRoles.push('teacher', 'staff');
  // مشرف المركز يُعيَّن من بطاقته (D101): مشرف واحد يحلّ الجديد محل السابق، فلا يُعرض دوراً في نموذج الإضافة
  const canAppoint = can(me, 'centers.assign_supervisor', id);
  // spec/125: زر المعلم بحسب صفته
  const teachingKinds = can(me, 'circles.teacher_open', id) || can(me, 'courses.request', id) ? await getTeachingKinds(supabase) : [];
  // رابط «مزامنة الركيزة» في مركز الركيزة وحده (D231 ب)
  const rk = can(me, 'sync.rakeeza', id) || can(me, 'settings.rakeeza') ? await supabase.rpc('rakeeza_sync_status') : null;
  const isRakeezaCenter = !!rk && !rk.error && (rk.data as { center_id: string | null } | null)?.center_id === id;
  const supervisorRow = (staff ?? []).find((m) => m.role === 'center_supervisor' && !m.amir_group_id) ?? null;
  const amirRow = (staff ?? []).find((m) => m.role === 'center_supervisor' && m.amir_group_id) ?? null;
  const amirName = (amirRow?.profiles as unknown as { full_name: string } | null)?.full_name ?? null;
  const { data: amirGroup } = amirRow ? await supabase.from('center_groups').select('name').eq('id', amirRow.amir_group_id as string).maybeSingle() : { data: null };
  const amirTitle = amirGroup ? `${RT.centers_amir ?? 'أمير مراكز'} ${amirGroup.name as string}` : null;
  const supervisorName = (supervisorRow?.profiles as unknown as { full_name: string } | null)?.full_name ?? null;
  const supervisors = supervisorName ? [supervisorName] : [];

  // من يصلح للتعيين: حسابات الطاقم النشطة (أعضاء المركز أولاً)
  let supervisorOptions: SupervisorOption[] = [];
  if (canAppoint && tab === 'staff') {
    const { data: cand, error: candErr } = await supabase.from('profiles').select('id, full_name, username').eq('account_kind', 'staff').eq('active', true).is('archived_at', null).order('full_name').limit(500);
    if (candErr) throw new Error(candErr.message);
    const memberIds = new Set((staff ?? []).map((m) => m.user_id as string));
    supervisorOptions = (cand ?? []).filter((c) => c.id !== supervisorRow?.user_id).map((c) => ({ id: c.id as string, name: c.full_name as string, username: (c.username as string | null) ?? null, inCenter: memberIds.has(c.id as string) }));
  }

  const circleList = (list: typeof activeCircles, noun: string) =>
    list.length ? (
      <CollapsibleList
        limit={6}
        noun={noun}
        listClass="grid gap-3 md:grid-cols-2"
        items={list.map((c) => {
          const m = metrics.get(c.id);
          const att = m ? pct(m.att_present, m.att_base) : null;
          return {
            key: c.id,
            text: `${c.name} ${c.sub_code ?? ''} ${c.group_note ?? ''} ${teacherOf.get(c.id) ?? ''}`,
            node: (
            <li>
              <Link href={circleHref(c)} className={`group block rounded-2xl border border-line bg-white p-4 shadow-card transition hover:shadow-hover ${kindStripe(c.type)}`}>
                <div className="flex items-start justify-between gap-2">
                  <div className="min-w-0">
                    <h3 className="truncate text-base font-extrabold text-navy group-hover:underline">{c.name}{c.sub_code ? <span className="ms-1.5 rounded bg-gold-soft px-1.5 text-[11px] font-bold text-gold-700">{c.sub_code}</span> : null}{c.group_note ? <span className="ms-1.5 text-[11px] font-normal text-ink-muted">- {c.group_note}</span> : null}</h3>
                    <p className="text-xs text-ink-muted">{teacherOf.get(c.id) ? `المعلم: ${teacherOf.get(c.id)}` : 'لم يُعيَّن معلم رئيسي'}</p>
                  </div>
                  <div className="flex shrink-0 flex-col items-end gap-1">
                    <Badge tone="gray">{m?.students ?? 0} طالب</Badge>
                    {lacksTeacher({ active: c.active, students: m?.students ?? 0, teacher: teacherOf.get(c.id) }) ? <Badge tone="gold">بلا معلم</Badge> : null}
                  </div>
                </div>
                <div className="mt-3 grid grid-cols-3 gap-2 text-center">
                  <div className="rounded-xl bg-gold-soft px-2 py-2">
                    <div className="text-lg font-extrabold tabular-nums text-gold-700">{formatQuarters(m?.new_quarters ?? 0)}</div>
                    <div className="text-[11px] font-bold text-ink-muted">حفظ جديد</div>
                  </div>
                  <div className="rounded-xl bg-ok-bg px-2 py-2">
                    <div className="text-lg font-extrabold tabular-nums text-ok-fg">{formatQuarters(m?.review_quarters ?? 0)}</div>
                    <div className="text-[11px] font-bold text-ink-muted">مراجعة</div>
                  </div>
                  <div className="rounded-xl bg-navy-50 px-2 py-2">
                    <div className="text-lg font-extrabold tabular-nums text-navy">{att === null ? '—' : `${att}%`}</div>
                    <div className="text-[11px] font-bold text-ink-muted">الحضور</div>
                  </div>
                </div>
                {m && m.students ? (
                  <div className="mt-3">
                    <Meter value={m.active_students} max={m.students} tone="navy" label="طلاب سُجّلت لهم أعمال هذا الشهر" />
                    <p className="mt-1 text-[11px] text-ink-muted">
                      {m.active_students} من {m.students} سُجّلت لهم أعمال هذا الشهر{m.juz_completed ? ` · ${m.juz_completed} جزء أُتمّ` : ''}
                    </p>
                  </div>
                ) : null}
              </Link>
            </li>
            ),
          };
        })}
      />
    ) : null;

  return (
    <div className="space-y-6">
      <EntityHero
        back={{ href: '/centers', label: 'مراكز الأكاديمية' }}
        title={center.name}
        meta={
          <>
            {center.is_online ? <span className="font-bold text-gold-300">مركز أونلاين</span> : null}
            <span>{countryName(center.country_code)}</span>
            <span>العملة: {center.currency}</span>
            <span>{hifz.length} حلقة تحفيظ · {courses.length} دورة قائمة · {byState.finished.length} منتهية · {(staff ?? []).length} من الطاقم</span>
            {supervisors.length ? <span>المشرف: {supervisors.join('، ')}</span> : <span className="text-gold-300">لا مشرف للمركز بعد</span>}
            {amirName ? <span className="ms-3">{amirTitle}: {amirName}</span> : null}
          </>
        }
        actions={
          !center.active || isRakeezaCenter ? (
            <>
              {isRakeezaCenter ? (
                <Link href="/settings/rakeeza" className={btnPrimary}>
                  مزامنة الركيزة
                </Link>
              ) : null}
              {!center.active ? <Badge tone="red">المركز متوقف</Badge> : null}
            </>
          ) : undefined
        }
      />

      {/* أربعة مؤشرات للشهر الحالي، لكل منها لون ومعنى */}
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <Kpi label="الطلاب النشطون" value={studentCount ?? 0} unit="طالب" hint={`في ${activeCircles.length} حلقة ودورة`} icon="students" accent="navy" />
        <Kpi label={`الحفظ الجديد · ${month}`} value={formatQuarters(sum('new_quarters'))} hint="مجموع ما حفظه طلاب المركز هذا الشهر" icon="book" accent="gold" />
        <Kpi label={`المراجعة · ${month}`} value={formatQuarters(sum('review_quarters'))} hint="مجموع المراجعة والتثبيت هذا الشهر" icon="check" accent="green" />
        <Kpi label="نسبة الحضور" value={attPct === null ? '—' : `${attPct}%`} hint={attPct === null ? 'لم يُسجَّل حضور هذا الشهر' : 'حاضر ومتأخر من غير المعذورين'} icon="clock" accent="info" />
      </div>

      {/* تبويبات المركز */}
      <TabBar base={`/centers/${id}`} tabs={TABS.map(([k, l]) => [k, k === 'hifz' ? `${l} (${hifz.length})` : k === 'courses' ? `${l} (${courses.length})` : l] as [string, string])} current={tab} label="أقسام المركز" />

      {tab === 'hifz' ? (
        <div className="space-y-6">
          <Section
            title="حلقات التحفيظ"
            subtitle={`تقدّم كل حلقة في ${month}: الحفظ الجديد والمراجعة بالصفحات، ونسبة الحضور`}
            action={
              can(me, 'circles.manage', id) ? (
                <Link href={`/circles?center=${id}`} className="text-sm font-bold text-gold-700 hover:underline">
                  إدارة حلقات المركز
                </Link>
              ) : can(me, 'circles.teacher_open', id) && teachingKinds.includes('hifz') ? (
                // D190: افتتاح المعلم حلقة تحفيظ من صفحة مركزه (D186)، والمركز محدد مسبقاً
                <Link href={`/circles/open?center=${id}`} className={btnPrimary}>
                  افتتاح حلقة تحفيظ
                </Link>
              ) : undefined
            }
          >
            {circleList(hifz, "حلقة") ?? <Empty>لا حلقات تحفيظ في هذا المركز.</Empty>}
          </Section>
        </div>
      ) : null}

      {tab === 'courses' ? (
        <Section
          title="الدورات"
          subtitle="دورات التجويد والتلاوة والعلوم الشرعية في المركز"
          action={
            // من يدير دورات المركز ويدرّس فيه (مشرف معلم) يرى الرابطين: دورته هو تمر بالاعتماد (spec/125)
            <div className="flex flex-wrap items-center gap-3">
              {can(me, 'circles.manage', id) ? (
                <Link href={`/circles?center=${id}`} className="text-sm font-bold text-gold-700 hover:underline">
                  إدارة دورات المركز
                </Link>
              ) : null}
              {can(me, 'courses.request', id) && teachingKinds.includes('course') ? (
                <>
                  <Link href="/course-requests" className="text-sm font-bold text-gold-700 hover:underline">
                    طلباتي
                  </Link>
                  <Link href={`/course-requests/new?center=${id}`} className={btnPrimary}>
                    إضافة دورة جديدة
                  </Link>
                </>
              ) : null}
            </div>
          }
        >
          <CoursesView
            courses={centerCourses}
            view={courseView(state)}
            hrefs={{ running: `/centers/${id}?tab=courses&state=running`, finished: `/centers/${id}?tab=courses&state=finished`, stopped: `/centers/${id}?tab=courses&state=stopped` }}
          />
        </Section>
      ) : null}

      {tab === 'staff' ? (
        <Section title="الطاقم" subtitle="المعلمون والمشرفون والموظفون في هذا المركز">
          <div className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-line bg-white p-4 shadow-card">
            <div>
              <p className="text-xs font-bold text-gold-700">مشرف المركز</p>
              {supervisorName ? (
                <p className="text-lg font-extrabold text-navy">
                  {supervisorName}
                  <span className="ms-2 text-xs font-bold text-ink-muted">منذ {supervisorRow?.valid_from}</span>
                </p>
              ) : (
                <p className="text-base font-extrabold text-gold-700">لم يُعيَّن مشرف لهذا المركز بعد</p>
              )}
              <p className="text-xs text-ink-muted">للمركز مشرف واحد، وله كل صلاحيات المركز (الطلاب والطاقم والحلقات والدورات).</p>
            </div>
            {canAppoint ? <AppointSupervisor centerId={id} centerName={center.name} currentName={supervisorName} options={supervisorOptions} /> : null}
          </div>
          {staffRoles.length ? (
            <details className="rounded-2xl border border-line bg-white p-4 shadow-card">
              <summary className="cursor-pointer text-sm font-bold text-navy">إضافة عضو للطاقم</summary>
              <div className="mt-3">
                <StaffCreateForm centers={[{ id, name: center.name }]} roles={staffRoles} defaultCenterId={id} />
              </div>
            </details>
          ) : null}
          {staff?.length ? (
            <div className="overflow-x-auto rounded-2xl border border-line bg-white shadow-card">
              <table className="w-full min-w-[40rem] text-sm">
                <thead className="bg-navy-50 text-navy">
                  <tr>
                    {['الاسم', 'الدور', 'اسم الدخول', 'الإجراءات'].map((h) => (
                      <th key={h} className="px-4 py-3 text-start text-xs font-extrabold">{h}</th>
                    ))}
                  </tr>
                </thead>
                <tbody className="divide-y divide-line">
                  {staff.map((m) => {
                    const p = m.profiles as unknown as { full_name: string; username: string | null; email: string | null; active: boolean } | null;
                    const login = p?.username ?? p?.email ?? '';
                    const manage = !m.amir_group_id && can(me, m.role === 'center_supervisor' ? 'centers.assign_supervisor' : 'staff.manage', id);
                    return (
                      <tr key={m.id} className="hover:bg-paper">
                        <td className="px-4 py-3 text-start">
                          <Link href={`/staff/${m.user_id}`} className="font-bold text-navy hover:underline">{p?.full_name ?? '—'}</Link>
                          {p && !p.active ? <span className="ms-2"><Badge tone="red">معطَّل</Badge></span> : null}
                        </td>
                        <td className="px-4 py-3 text-start">
                          <Badge tone={m.role === 'center_supervisor' ? 'gold' : 'gray'}>{m.amir_group_id ? (amirTitle ?? RT.centers_amir) : (RT[m.role] ?? m.role)}</Badge>
                        </td>
                        <td className="px-4 py-3 text-start">
                          <span dir="ltr" className="font-mono text-xs text-ink-muted">{login || '—'}</span>
                        </td>
                        <td className="px-4 py-3 text-start">
                          <div className="flex flex-wrap items-center gap-2">
                            {can(me, 'staff.reset_password') && login ? <ResetPasswordButton userId={m.user_id} login={login} /> : null}
                            {/* المعلم يخرج باختيار من يتولى حلقاته (D303)؛ ومشرف المركز المعلم فيه تُنهى صفته معلماً وحدها */}
                            {!manage ? null : m.role === 'teacher' && m.user_id !== me.profile.id && !(staff ?? []).some((o) => o.user_id === m.user_id && o.role === 'center_supervisor')
                              ? <RemoveFromCenter userId={m.user_id} centerId={id} label="إنهاء العضوية" />
                              : <MembershipEnd userId={m.user_id} centerId={id} role={m.role} />}
                          </div>
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          ) : (
            <Empty>لا طاقم في هذا المركز بعد.</Empty>
          )}
        </Section>
      ) : null}

      {tab === 'info' ? (
        <CenterEditForm center={center} canManage={can(me, 'centers.manage', id)} canSettings={can(me, 'center_settings.manage', id)} />
      ) : null}
    </div>
  );
}
