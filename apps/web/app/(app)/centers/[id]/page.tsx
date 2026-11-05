import { UUID_RE } from '@/lib/uuid';
import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import type { ReactNode } from 'react';
import { Icon } from '@/components/icons';
import { ResetPasswordButton } from '@/components/ResetPasswordButton';
import { StaffCreateForm } from '@/components/StaffCreateForm';
import { Badge, Card, Empty, Meter } from '@/components/ui';
import { countryName } from '@/lib/countries';
import { ROLE_LABELS_AR } from '@/lib/gate';
import { can } from '@/lib/me';
import { formatQuarters } from '@/lib/quarters';
import { requireSession } from '@/lib/server/session';
import { CenterEditForm } from './CenterEditForm';
import { MembershipEnd } from './MembershipEnd';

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
  ['circles', 'الحلقات والدورات'],
  ['staff', 'الطاقم'],
  ['info', 'بيانات المركز'],
] as const;
type Tab = (typeof TABS)[number][0];

const pct = (a: number, b: number) => (b > 0 ? Math.round((a / b) * 100) : null);

/** مؤشر رئيسي: لون ومعنى مختلفان لكل مؤشر، والرقم أكبر عنصر في البطاقة (ملاحظة المالك 2026-11-05) */
function Kpi({ label, value, unit, hint, icon, accent }: { label: string; value: string | number; unit?: string; hint: string; icon: keyof typeof Icon; accent: 'navy' | 'gold' | 'green' | 'info' }) {
  const ring = { navy: 'border-s-navy', gold: 'border-s-gold', green: 'border-s-emerald-600', info: 'border-s-sky-600' }[accent];
  const chip = { navy: 'bg-navy-50 text-navy', gold: 'bg-gold-soft text-gold-700', green: 'bg-ok-bg text-ok-fg', info: 'bg-info-bg text-info-fg' }[accent];
  return (
    <div className={`rounded-2xl border border-line border-s-4 ${ring} bg-white p-5 shadow-card`}>
      <div className="flex items-center gap-2 text-sm font-bold text-ink-muted">
        <span className={`flex h-8 w-8 items-center justify-center rounded-lg ${chip}`}>{Icon[icon]('h-4 w-4')}</span>
        {label}
      </div>
      <div className="mt-3 flex items-baseline gap-1.5">
        <span className="text-4xl font-extrabold tabular-nums leading-none text-navy">{value}</span>
        {unit ? <span className="text-sm font-bold text-ink-muted">{unit}</span> : null}
      </div>
      <p className="mt-2 text-xs text-ink-muted">{hint}</p>
    </div>
  );
}

function Section({ title, subtitle, action, children }: { title: string; subtitle?: string; action?: ReactNode; children: ReactNode }) {
  return (
    <section className="space-y-3">
      <div className="flex flex-wrap items-end justify-between gap-3 border-b-2 border-gold/60 pb-2">
        <div>
          <h2 className="text-lg font-extrabold text-navy">{title}</h2>
          {subtitle ? <p className="text-sm text-ink-muted">{subtitle}</p> : null}
        </div>
        {action}
      </div>
      {children}
    </section>
  );
}

/**
 * صفحة المركز (إعادة هيكلة بطلب المالك، spec/32): ترويسة بهوية المركز، ثم أربعة مؤشرات للشهر الحالي بمعانٍ واضحة،
 * ثم تبويبات: الحلقات (بتقدّم كل حلقة هذا الشهر)، والطاقم (بإجراءات مفيدة)، وبيانات المركز للقراءة مع زر تعديل.
 * كل الروابط تبقى في نطاق المركز نفسه.
 */
export default async function CenterPage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ tab?: string }> }) {
  const { id } = await params;
  const { tab: tabParam } = await searchParams;
  const tab: Tab = TABS.some(([k]) => k === tabParam) ? (tabParam as Tab) : 'circles';
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();

  const { data: center } = await supabase.from('centers').select('*').eq('id', id).maybeSingle().throwOnError();
  if (!center) notFound();

  const [{ data: staff }, { data: circles }, { count: studentCount }, { data: teachers }] = await checkedAll([
    supabase.from('center_memberships').select('id, user_id, role, profiles(full_name, username, email, active)').eq('center_id', id).eq('active', true).order('role'),
    supabase.from('circles').select('id, name, type, active').eq('center_id', id).order('name'),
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
  const courses = activeCircles.filter((c) => c.type === 'course');

  const staffRoles: ('teacher' | 'center_supervisor' | 'staff')[] = [];
  if (can(me, 'users.create_staff', id)) staffRoles.push('teacher', 'staff');
  if (can(me, 'centers.assign_supervisor', id)) staffRoles.push('center_supervisor');
  const supervisors = (staff ?? []).filter((m) => m.role === 'center_supervisor').map((m) => (m.profiles as unknown as { full_name: string } | null)?.full_name).filter(Boolean);

  const circleList = (list: typeof activeCircles) =>
    list.length ? (
      <ul className="grid gap-3 md:grid-cols-2">
        {list.map((c) => {
          const m = metrics.get(c.id);
          const att = m ? pct(m.att_present, m.att_base) : null;
          return (
            <li key={c.id}>
              <Link href={`/circles/${c.id}`} className="group block rounded-2xl border border-line bg-white p-4 shadow-card transition hover:border-gold hover:shadow-hover">
                <div className="flex items-start justify-between gap-2">
                  <div className="min-w-0">
                    <h3 className="truncate text-base font-extrabold text-navy group-hover:underline">{c.name}</h3>
                    <p className="text-xs text-ink-muted">{teacherOf.get(c.id) ? `المعلم: ${teacherOf.get(c.id)}` : 'لم يُعيَّن معلم رئيسي'}</p>
                  </div>
                  <Badge tone="gray">{m?.students ?? 0} طالب</Badge>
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
          );
        })}
      </ul>
    ) : null;

  return (
    <div className="space-y-6">
      {/* الترويسة: هوية المركز وما يميزه */}
      <section className="relative overflow-hidden rounded-[18px] bg-navy-gradient p-6 text-white shadow-lift md:p-8">
        <div className="flex flex-wrap items-start justify-between gap-4">
          <div>
            <Link href="/centers" className="inline-flex items-center gap-1 text-xs font-bold text-gold-300 hover:underline">
              مراكز الأكاديمية
            </Link>
            <h1 className="mt-1 text-2xl font-extrabold md:text-3xl">{center.name}</h1>
            <p className="mt-2 flex flex-wrap gap-x-4 gap-y-1 text-sm text-white/75">
              <span>{countryName(center.country_code)}</span>
              <span>العملة: {center.currency}</span>
              <span>{hifz.length} حلقة تحفيظ · {courses.length} دورة · {(staff ?? []).length} من الطاقم</span>
              {supervisors.length ? <span>المشرف: {supervisors.join('، ')}</span> : <span className="text-gold-300">لا مشرف للمركز بعد</span>}
            </p>
          </div>
          {!center.active ? <Badge tone="red">المركز متوقف</Badge> : null}
        </div>
      </section>

      {/* أربعة مؤشرات للشهر الحالي، لكل منها لون ومعنى */}
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <Kpi label="الطلاب النشطون" value={studentCount ?? 0} unit="طالب" hint={`في ${activeCircles.length} حلقة ودورة`} icon="students" accent="navy" />
        <Kpi label={`الحفظ الجديد · ${month}`} value={formatQuarters(sum('new_quarters'))} hint="مجموع ما حفظه طلاب المركز هذا الشهر" icon="book" accent="gold" />
        <Kpi label={`المراجعة · ${month}`} value={formatQuarters(sum('review_quarters'))} hint="مجموع المراجعة والتثبيت هذا الشهر" icon="check" accent="green" />
        <Kpi label="نسبة الحضور" value={attPct === null ? '—' : `${attPct}%`} hint={attPct === null ? 'لم يُسجَّل حضور هذا الشهر' : 'حاضر ومتأخر من غير المعذورين'} icon="clock" accent="info" />
      </div>

      {/* تبويبات المركز */}
      <nav className="flex gap-1 overflow-x-auto rounded-2xl border border-line bg-white p-1.5 shadow-card" aria-label="أقسام المركز">
        {TABS.map(([k, label]) => (
          <Link
            key={k}
            href={`/centers/${id}?tab=${k}`}
            aria-current={tab === k ? 'page' : undefined}
            className={`whitespace-nowrap rounded-xl px-4 py-2 text-sm font-bold transition ${tab === k ? 'bg-gold-gradient text-navy-900 shadow' : 'text-navy hover:bg-navy-50'}`}
          >
            {label}
          </Link>
        ))}
      </nav>

      {tab === 'circles' ? (
        <div className="space-y-6">
          <Section
            title="حلقات التحفيظ"
            subtitle={`تقدّم كل حلقة في ${month}: الحفظ الجديد والمراجعة بالصفحات، ونسبة الحضور`}
            action={
              can(me, 'circles.manage', id) ? (
                <Link href={`/circles?center=${id}`} className="text-sm font-bold text-gold-700 hover:underline">
                  إدارة حلقات المركز
                </Link>
              ) : undefined
            }
          >
            {circleList(hifz) ?? <Empty>لا حلقات تحفيظ في هذا المركز.</Empty>}
          </Section>
          {courses.length ? (
            <Section title="الدورات" subtitle="دورات التجويد والتلاوة والعلوم الشرعية في المركز">
              {circleList(courses)}
            </Section>
          ) : null}
        </div>
      ) : null}

      {tab === 'staff' ? (
        <Section title="الطاقم" subtitle="المعلمون والمشرفون والموظفون في هذا المركز">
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
                    const manage = can(me, m.role === 'center_supervisor' ? 'centers.assign_supervisor' : 'staff.manage', id);
                    return (
                      <tr key={m.id} className="hover:bg-paper">
                        <td className="px-4 py-3 text-start">
                          <Link href={`/staff/${m.user_id}`} className="font-bold text-navy hover:underline">{p?.full_name ?? '—'}</Link>
                          {p && !p.active ? <span className="ms-2"><Badge tone="red">معطَّل</Badge></span> : null}
                        </td>
                        <td className="px-4 py-3 text-start">
                          <Badge tone={m.role === 'center_supervisor' ? 'gold' : 'gray'}>{ROLE_LABELS_AR[m.role] ?? m.role}</Badge>
                        </td>
                        <td className="px-4 py-3 text-start">
                          <span dir="ltr" className="font-mono text-xs text-ink-muted">{login || '—'}</span>
                        </td>
                        <td className="px-4 py-3 text-start">
                          <div className="flex flex-wrap items-center gap-2">
                            {can(me, 'staff.reset_password') && login ? <ResetPasswordButton userId={m.user_id} login={login} /> : null}
                            {manage ? <MembershipEnd userId={m.user_id} centerId={id} role={m.role} /> : null}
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
