import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, Empty, Notice } from '@/components/ui';
import { ListHeader, field } from '@/components/ListKit';
import { Section, TabBar } from '@/components/PageKit';
import { normalizeArabic } from '@/lib/arabic';
import { isPermissionsManager, screenHidden, studentsView, type EffectivePermission, type ScreenRules } from '@/lib/me';
import { EDITABLE_ROLES, PERMISSION_GROUPS, PERMISSION_LABELS, SCREEN_ROLES } from '@/lib/permission-labels';
import { SCREENS } from '@/lib/screens';
import { checkedAll } from '@/lib/server/query';
import { getRoleTitles } from '@/lib/server/role-titles';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { RolePermControl, RoleScreenControl, UserPermControl, UserScreenControl } from './Controls';

const TABS = [['roles', 'صلاحيات الأدوار'], ['screens', 'الشاشات'], ['users', 'المستخدمون']] as const;
const SCOPE_AR: Record<string, string> = { global: 'كل المراكز', center: 'مركزه', circle: 'حلقاته', self: 'نفسه', children: 'أبناؤه' };
const QUAL_AR: Record<string, string> = { hifz: 'التحفيظ فقط', course: 'الدورات فقط' };
const STUDENTS_AR = { full: 'ظاهرة', own: 'طلاب حلقاته', none: 'مخفية' } as const;

interface Profile extends ScreenRules {
  id: string;
  full_name: string;
  account_kind: string;
  active: boolean;
  global_roles: string[];
  memberships: { role: string; center: string }[];
  grants: { permission: string; center_id: string | null }[];
  denials: string[];
  effective: EffectivePermission[];
}

/** D160: نظام الصلاحيات لمدير النظام ومدير الأكاديمية: صلاحيات كل دور، وشاشاته، واستثناءات المستخدمين */
export default async function PermissionsPage({ searchParams }: { searchParams: Promise<{ tab?: string; role?: string; q?: string; user?: string }> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  if (!isPermissionsManager(me)) notFound();
  const RT = await getRoleTitles(supabase);
  const tab = TABS.some(([k]) => k === sp.tab) ? (sp.tab as (typeof TABS)[number][0]) : 'roles';
  const title = (r: string) => RT[r] ?? r;

  return (
    <div className="space-y-6">
      <ListHeader title="الصلاحيات" subtitle="ما يفعله كل دور، وما يراه من الشاشات، واستثناءات أشخاص بعينهم. يسري التعديل فوراً، ويُسجَّل في سجل التدقيق" />
      <TabBar base="/settings/permissions" tabs={TABS} current={tab} label="أقسام الصلاحيات" />
      {tab === 'roles' ? <RolesTab role={sp.role} title={title} supabase={supabase} /> : null}
      {tab === 'screens' ? <ScreensTab title={title} supabase={supabase} /> : null}
      {tab === 'users' ? <UsersTab q={sp.q} user={sp.user} title={title} supabase={supabase} /> : null}
    </div>
  );
}

type Supabase = Awaited<ReturnType<typeof requireSession>>['supabase'];

async function RolesTab({ role: roleParam, title, supabase }: { role?: string; title: (r: string) => string; supabase: Supabase }) {
  const role = (EDITABLE_ROLES as readonly string[]).includes(roleParam ?? '') ? roleParam! : 'secretary';
  const [{ data: base }, { data: overrides }, { data: counts }] = await checkedAll([
    supabase.from('role_permissions').select('permission, scope, qualifier').eq('role', role),
    supabase.from('role_permission_overrides').select('permission, mode, scope, note').eq('role', role),
    supabase.from('role_permission_overrides').select('role'),
  ]);
  const baseOf = new Map((base ?? []).map((b) => [b.permission as string, b]));
  const overOf = new Map((overrides ?? []).map((o) => [o.permission as string, o]));
  const changed = new Map<string, number>();
  for (const c of counts ?? []) changed.set(c.role, (changed.get(c.role) ?? 0) + 1);

  return (
    <>
      <nav className="flex flex-wrap gap-2" aria-label="الأدوار">
        {EDITABLE_ROLES.map((r) => (
          <Link
            key={r}
            href={`/settings/permissions?tab=roles&role=${r}`}
            aria-current={r === role ? 'page' : undefined}
            className={`inline-flex items-center gap-1.5 rounded-xl border px-3.5 py-2 text-sm font-bold ${r === role ? 'border-gold bg-gold-soft text-gold-700' : 'border-line bg-white text-navy hover:border-gold/60'}`}
          >
            {title(r)}
            {changed.get(r) ? <Badge tone="gold">{changed.get(r)}</Badge> : null}
          </Link>
        ))}
      </nav>
      <Notice kind="info">
        «افتراضي» ما تقرره مصفوفة الأكاديمية لهذا الدور، و«سحب» و«منح» يغيّرانه لكل من يحمل الدور. دور {title('admin')} محمي لا يُعدَّل.
        {role === 'teacher' ? ' صلاحيات المعلم الجديدة تُمنح لمعلم بعينه من تبويب «المستخدمون»، لأن منحها للدور يسري على المركز كله.' : null}
      </Notice>
      {PERMISSION_GROUPS.map((g) => (
        <Section key={g.title} title={g.title}>
          <ul className="divide-y divide-line">
            {g.codes.map((code) => {
              const b = baseOf.get(code);
              const o = overOf.get(code);
              const state = (o?.mode as 'grant' | 'revoke' | undefined) ?? 'default';
              const now = state === 'grant' || (state === 'default' && !!b);
              return (
                <li key={code} className="grid items-center gap-2 py-2.5 sm:grid-cols-[1fr_auto]">
                  <div className="min-w-0">
                    <p className="font-bold text-navy">
                      {PERMISSION_LABELS[code] ?? code}{' '}
                      {now ? <Badge tone="green">يملكها</Badge> : <Badge tone="gray">لا يملكها</Badge>}
                    </p>
                    <p className="text-xs text-ink-muted">
                      <span dir="ltr">{code}</span>
                      {b ? ` · افتراضياً: ${SCOPE_AR[b.scope] ?? b.scope}${b.qualifier ? `، ${QUAL_AR[b.qualifier] ?? b.qualifier}` : ''}` : ''}
                      {state === 'grant' && o?.scope ? ` · ممنوحة بنطاق ${SCOPE_AR[o.scope]}` : ''}
                    </p>
                  </div>
                  <RolePermControl role={role} perm={code} state={state} base={!!b} label={PERMISSION_LABELS[code] ?? code} teacherLocked={role === 'teacher'} />
                </li>
              );
            })}
          </ul>
        </Section>
      ))}
    </>
  );
}

async function ScreensTab({ title, supabase }: { title: (r: string) => string; supabase: Supabase }) {
  const { data: hidden } = await supabase.from('role_hidden_screens').select('role, screen');
  const isHidden = (role: string, screen: string) => (hidden ?? []).some((h) => h.role === role && h.screen === screen);
  return (
    <>
      <Notice kind="info">
        إخفاء الشاشة يزيلها من القائمة ويمنع فتحها، ولا يسحب الصلاحيات التي تعتمد عليها شاشات أخرى (الحلقة تبقى تعرض طلابها مثلاً).
        وتبقى الشاشة ظاهرة لمن يحمل دوراً آخر لم تُخفَ عنه؛ ومن جمع الدور مع «{title('teacher')}» وأُخفيت عنه شاشة الطلاب يرى طلاب حلقاته فقط.
        دور {title('admin')} يرى كل شيء.
      </Notice>
      {SCREEN_ROLES.map((role) => (
        <Section key={role} title={title(role)}>
          <ul className="grid gap-x-6 gap-y-2 md:grid-cols-2">
            {SCREENS.map((s) => (
              <li key={s.code} className="flex items-center justify-between gap-3 border-b border-line py-2">
                <span className="text-sm font-bold text-navy">
                  {s.label} <span className="text-xs font-normal text-ink-muted">({s.group})</span>
                </span>
                <RoleScreenControl role={role} screen={s.code} hidden={isHidden(role, s.code)} label={`${s.label}: ${title(role)}`} />
              </li>
            ))}
          </ul>
        </Section>
      ))}
    </>
  );
}

async function UsersTab({ q, user, title, supabase }: { q?: string; user?: string; title: (r: string) => string; supabase: Supabase }) {
  const term = normalizeArabic(q ?? '').replace(/[%_]/g, '').trim();
  const { data: found } = term
    ? await supabase.from('profiles').select('id, full_name').eq('account_kind', 'staff').is('archived_at', null).ilike('name_norm', `%${term}%`).order('full_name').limit(20)
    : { data: [] as { id: string; full_name: string }[] };
  let profile: Profile | null = null;
  if (user && UUID_RE.test(user)) {
    const { data } = await supabase.rpc('permissions_profile', { p_user: user });
    profile = (data ?? null) as Profile | null;
  }
  const isAdmin = !!profile?.global_roles.includes('admin');
  const subject = profile ? { ...profile, memberships: profile.memberships.map((m) => ({ role: m.role, center_id: '' })) } : null;
  const roles = profile ? [...profile.global_roles.map(title), ...profile.memberships.map((m) => `${title(m.role)} (${m.center})`)] : [];

  return (
    <>
      <form action="/settings/permissions" className="flex flex-wrap items-center gap-2">
        <input type="hidden" name="tab" value="users" />
        <input name="q" defaultValue={q ?? ''} placeholder="ابحث عن معلم أو موظف بالاسم…" aria-label="بحث بالاسم" className={`${field} min-w-[16rem] flex-1`} />
        <button type="submit" className="h-11 rounded-xl bg-navy px-5 text-sm font-bold text-white">بحث</button>
      </form>
      {term ? (
        found?.length ? (
          <ul className="flex flex-wrap gap-2">
            {found.map((p) => (
              <li key={p.id}>
                <Link href={`/settings/permissions?tab=users&q=${encodeURIComponent(q ?? '')}&user=${p.id}`} aria-current={p.id === user ? 'page' : undefined} className={`inline-block rounded-xl border px-3 py-1.5 text-sm font-bold ${p.id === user ? 'border-gold bg-gold-soft text-gold-700' : 'border-line bg-white text-navy hover:border-gold/60'}`}>
                  {p.full_name}
                </Link>
              </li>
            ))}
          </ul>
        ) : <Empty>لا أحد من الطاقم بهذا الاسم.</Empty>
      ) : null}

      {profile ? (
        <>
          <Section title={profile.full_name} subtitle={roles.length ? roles.join('، ') : 'بلا دور'}>
            {isAdmin ? <Notice kind="info">{title('admin')} لا تُسحب صلاحياته ولا تُخفى عنه شاشة.</Notice> : (
              <p className="text-sm text-ink-muted">الاستثناء هنا يخص هذا الشخص وحده ويغلب أدواره: «منح» صلاحية لا يملكها، و«سحب» صلاحية يملكها بدوره، و«إظهار» أو «إخفاء» شاشة.</p>
            )}
          </Section>
          {!isAdmin ? (
            <>
              <Section title="الشاشات">
                <ul className="grid gap-x-6 gap-y-2 md:grid-cols-2">
                  {SCREENS.map((s) => {
                    const own = profile!.user_screens?.[s.code];
                    const shownLabel = s.code === 'students' ? STUDENTS_AR[studentsView(subject!)] : screenHidden(subject!, s.code) ? 'مخفية' : 'ظاهرة';
                    return (
                      <li key={s.code} className="flex items-center justify-between gap-3 border-b border-line py-2">
                        <span className="text-sm font-bold text-navy">
                          {s.label} <Badge tone={shownLabel === 'مخفية' ? 'red' : 'green'}>{shownLabel}</Badge>
                        </span>
                        <UserScreenControl user={profile!.id} screen={s.code} state={own === undefined ? 'default' : own ? 'hide' : 'show'} label={s.label} />
                      </li>
                    );
                  })}
                </ul>
              </Section>
              {PERMISSION_GROUPS.map((g) => (
                <Section key={g.title} title={g.title}>
                  <ul className="divide-y divide-line">
                    {g.codes.map((code) => {
                      const has = profile!.effective.some((e) => e.permission === code);
                      const denied = profile!.denials.includes(code);
                      const granted = profile!.grants.some((x) => x.permission === code && x.center_id === null);
                      return (
                        <li key={code} className="grid items-center gap-2 py-2.5 sm:grid-cols-[1fr_auto]">
                          <p className="font-bold text-navy">
                            {PERMISSION_LABELS[code] ?? code}{' '}
                            {has ? <Badge tone="green">يملكها</Badge> : <Badge tone="gray">لا يملكها</Badge>}
                            <span className="ms-2 text-xs font-normal text-ink-muted" dir="ltr">{code}</span>
                          </p>
                          <UserPermControl user={profile!.id} perm={code} state={denied ? 'deny' : granted ? 'grant' : 'default'} label={PERMISSION_LABELS[code] ?? code} />
                        </li>
                      );
                    })}
                  </ul>
                </Section>
              ))}
            </>
          ) : null}
        </>
      ) : user ? <Empty>لم يُعثر على هذا المستخدم.</Empty> : !term ? <Empty>ابحث عن شخص بالاسم لعرض صلاحياته وشاشاته واستثناءاته.</Empty> : null}
    </>
  );
}
