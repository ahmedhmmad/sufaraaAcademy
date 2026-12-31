// شاشة «المعلمون والطاقم» بتصميم المالك من فيجما (spec/138): صف واحد للشخص (D272)، والتصفية والترتيب والعدّ بلا خادم.
import { arabicIncludes } from './arabic';
import { circleName } from './circle-label';
import type { TeachingKind } from './server/teaching-kinds';
import { groupByPerson, type CenterRef } from './staff-people';
import { matchesKindFilter } from './teaching-kind-filter';

export interface StaffStudy {
  id: string;
  name: string;
  kind: TeachingKind;
  students: number;
}
export interface StaffRow {
  id: string;
  name: string;
  login: string;
  /** بصيغة 00… */
  phone: string;
  active: boolean;
  roles: string[];
  centers: CenterRef[];
  /** مراكزه بصفته معلماً: منها تُعرض الحلقات المتاحة للإسناد */
  teacherCenters: string[];
  studies: StaffStudy[];
  kinds: TeachingKind[];
  /** معلم لا إسناد سارياً له */
  idle: boolean;
}

interface ProfileRef { full_name: string; username: string | null; email: string | null; phone?: string | null; active: boolean }
export interface StaffSource {
  members: { user_id: string; role: string; centers: unknown; profiles: unknown }[];
  globals: { user_id: string; role: string; profiles: unknown }[];
  /** حسابات طاقم قد تكون بلا مركز ولا منصب */
  accounts: (ProfileRef & { id: string })[];
  teaching: { user_id: string; circle_id: string; circles: unknown }[];
  /** تسجيل نشط واحد لكل صف */
  enrollments: { circle_id: string }[];
  kinds: Record<string, TeachingKind[]>;
}

export function buildStaffRows(s: StaffSource): StaffRow[] {
  const students = new Map<string, number>();
  for (const e of s.enrollments) students.set(e.circle_id, (students.get(e.circle_id) ?? 0) + 1);

  const profiles = new Map<string, ProfileRef>();
  for (const a of s.accounts) profiles.set(a.id, a);
  for (const m of [...s.members, ...s.globals]) if (m.profiles) profiles.set(m.user_id, m.profiles as ProfileRef);

  const people = groupByPerson<{ user_id: string; role: string; centers?: unknown }>([...s.members, ...s.globals], (m) => (m.centers as CenterRef | null | undefined) ?? null);
  const known = new Set(people.map((p) => p.user_id));
  const all = [...people, ...s.accounts.filter((a) => !known.has(a.id)).map((a) => ({ user_id: a.id, items: [], roles: [], centers: [] }))];

  return all
    .map((p): StaffRow => {
      const profile = profiles.get(p.user_id);
      const mine = s.teaching.filter((t) => t.user_id === p.user_id);
      const studies = new Map<string, StaffStudy>();
      for (const t of mine) {
        const type = (t.circles as { type?: string } | null)?.type;
        if (type) studies.set(t.circle_id, { id: t.circle_id, name: circleName(t.circles), kind: type === 'course' ? 'course' : 'hifz', students: students.get(t.circle_id) ?? 0 });
      }
      return {
        id: p.user_id,
        name: profile?.full_name ?? '—',
        login: profile?.username ?? profile?.email ?? '',
        phone: (profile?.phone ?? '').replace(/^\+/, '00'),
        active: profile?.active ?? true,
        roles: p.roles,
        centers: p.centers,
        teacherCenters: s.members.filter((m) => m.user_id === p.user_id && m.role === 'teacher').flatMap((m) => (m.centers as CenterRef | null)?.id ?? []),
        // التحفيظ أولاً ثم الدورات
        studies: [...studies.values()].sort((a, b) => Number(a.kind === 'course') - Number(b.kind === 'course') || a.name.localeCompare(b.name, 'ar')),
        kinds: s.kinds[p.user_id] ?? [],
        idle: p.roles.includes('teacher') && !mine.length,
      };
    })
    .sort((a, b) => a.name.localeCompare(b.name, 'ar'));
}

const CENTER_ROLES = ['teacher', 'center_supervisor', 'staff'];
/** الأدوار العامة على مستوى الأكاديمية (المناصب) */
export const academyRoles = (r: Pick<StaffRow, 'roles'>): string[] => r.roles.filter((x) => !CENTER_ROLES.includes(x));

export const ROLE_TABS = [
  ['', 'الكل'],
  ['teacher', 'المعلمون'],
  ['center_supervisor', 'مشرفو المراكز'],
  ['staff', 'الموظفون'],
  ['academy', 'إدارة الأكاديمية'],
] as const;
export const NEEDS = [
  ['idle', 'معلمون بلا حلقة'],
  ['unplaced', 'بلا مركز ولا منصب'],
  ['disabled', 'حسابات معطّلة'],
] as const;

export const matchesRole = (r: StaffRow, role: string): boolean => !role || (role === 'academy' ? academyRoles(r).length > 0 : r.roles.includes(role));
export const matchesNeed = (r: StaffRow, need: string): boolean => !need || (need === 'idle' ? r.idle : need === 'unplaced' ? !r.roles.length : !r.active);

export interface StaffFilters { q: string; role: string; center: string; kind: string; status: string; need: string }
export const NO_FILTERS: StaffFilters = { q: '', role: '', center: '', kind: '', status: '', need: '' };

/** مرشحات الرابط؛ القيمة غير المعروفة تُهمل. idle=1 رابط الشاشة السابقة. */
export function filtersFromParams(sp: Record<string, string | string[] | undefined>): StaffFilters {
  const get = (k: string) => (typeof sp[k] === 'string' ? (sp[k] as string).trim() : '');
  const oneOf = (k: string, allowed: readonly string[]) => (allowed.includes(get(k)) ? get(k) : '');
  return {
    q: get('q'),
    center: get('center'),
    role: oneOf('role', ROLE_TABS.map(([k]) => k)),
    kind: oneOf('kind', ['hifz', 'course', 'both']),
    status: oneOf('status', ['active', 'inactive']),
    need: get('idle') === '1' ? 'idle' : oneOf('need', NEEDS.map(([k]) => k)),
  };
}

export function staffHref(f: StaffFilters): string {
  const q = new URLSearchParams();
  for (const [k, v] of Object.entries(f)) if (v.trim()) q.set(k, v.trim());
  return q.size ? `/staff?${q.toString()}` : '/staff';
}

export function filterStaff(rows: StaffRow[], f: StaffFilters): StaffRow[] {
  const q = f.q.trim();
  return rows.filter(
    (r) =>
      (!q || arabicIncludes(r.name, q) || r.login.toLowerCase().includes(q.toLowerCase())) &&
      matchesRole(r, f.role) &&
      (!f.center || r.centers.some((c) => c.id === f.center)) &&
      matchesKindFilter(r.kinds, f.kind) &&
      (!f.status || r.active === (f.status === 'active')) &&
      matchesNeed(r, f.need),
  );
}

/** طلاب نوع واحد: التحفيظ والدورات لا يُجمعان (D284) */
export const studentsOf = (r: StaffRow, kind: TeachingKind): number => r.studies.filter((s) => s.kind === kind).reduce((n, s) => n + s.students, 0);
export const studyKinds = (r: StaffRow): TeachingKind[] => (['hifz', 'course'] as const).filter((k) => r.studies.some((s) => s.kind === k));

export type StaffSort = 'name' | 'center' | 'studies' | 'students' | 'phone' | 'position' | 'login';
export function sortStaff(rows: StaffRow[], key: StaffSort, asc: boolean, roleTitle: (r: string) => string): StaffRow[] {
  const text = (r: StaffRow): string =>
    key === 'center' ? (r.centers[0]?.name ?? '') : key === 'studies' ? (r.studies[0]?.name ?? '') : key === 'position' ? academyRoles(r).map(roleTitle).join('') : key === 'phone' ? r.phone : key === 'login' ? r.login : r.name;
  const dir = asc ? 1 : -1;
  return [...rows].sort((a, b) => {
    if (key === 'students') return dir * (studentsOf(a, 'hifz') - studentsOf(b, 'hifz') || studentsOf(a, 'course') - studentsOf(b, 'course'));
    const x = text(a);
    const y = text(b);
    // الخانة الفارغة آخراً في الاتجاهين
    return x && y ? dir * x.localeCompare(y, 'ar', { numeric: true }) : Number(!x) - Number(!y);
  });
}

/** «53 معلماً» و«8 معلمين» و«معلم واحد» */
export function countAr(n: number, one: string, two: string, few: string, many: string): string {
  const m = n % 100;
  if (n === 1) return `${one} واحد`;
  if (n === 2) return two;
  return `${n} ${m >= 3 && m <= 10 ? few : m >= 11 ? many : one}`;
}

/** حرفا الصورة الرمزية: أول الاسم وأول العائلة بلا «ال» */
export function initials(name: string): string {
  const w = name.trim().split(/\s+/);
  return `${w[0]?.[0] ?? ''}${w.length > 1 ? ` ${w[w.length - 1]!.replace(/^ال(?=..)/, '')[0]}` : ''}`;
}
