// صفحة «المراكز» بتصميم المالك من فيجما (spec/139): صف لكل مركز، والتصفية والترتيب والتنبيهات بلا خادم.
import { arabicIncludes } from './arabic';
import { countryName } from './countries';
import { countAr } from './staff-directory';

export type Period = 'current' | 'previous';
/** أرقام المركز في الفترة (center_overview) */
export interface PeriodStats {
  id: string;
  att_total: number;
  att_present: number;
  new_quarters: number;
  review_quarters: number;
  exams: number;
  results: number;
  passed: number;
}
export interface CenterRow {
  id: string;
  name: string;
  code: string;
  country: string;
  currency: string;
  online: boolean;
  active: boolean;
  supervisor: string;
  hifz: number;
  hifzStudents: number;
  courses: number;
  courseStudents: number;
  staff: number;
  /** يملك المستخدم تعيين مشرف هذا المركز (D87، D101) */
  canAssign: boolean;
}

export interface CentersSource {
  centers: { id: string; name: string; code: string; country_code: string; currency: string; active: boolean; is_online: boolean }[];
  /** حلقات التحفيظ النشطة */
  hifz: { id: string; center_id: string }[];
  /** الدورات بحالتها (course_states): القائمة وحدها تُعدّ (D294) */
  courses: { circle_id: string; center_id: string; state: string }[];
  /** التسجيلات النشطة */
  enrollments: { circle_id: string; student_id: string }[];
  members: { center_id: string; role: string; amir_group_id: string | null; profiles: unknown }[];
  canAssign: (center: string) => boolean;
}

export function buildCenterRows(s: CentersSource): CenterRow[] {
  const place = new Map<string, { center: string; kind: 'hifz' | 'course' }>();
  for (const c of s.hifz) place.set(c.id, { center: c.center_id, kind: 'hifz' });
  for (const c of s.courses) if (c.state === 'running') place.set(c.circle_id, { center: c.center_id, kind: 'course' });
  const groups = new Map<string, number>();
  for (const { center, kind } of place.values()) groups.set(`${kind}:${center}`, (groups.get(`${kind}:${center}`) ?? 0) + 1);
  // الطالب مرة واحدة في النوع ولو كان في دورتين
  const students = new Map<string, Set<string>>();
  for (const e of s.enrollments) {
    const p = place.get(e.circle_id);
    if (!p) continue;
    const key = `${p.kind}:${p.center}`;
    if (!students.has(key)) students.set(key, new Set());
    students.get(key)!.add(e.student_id);
  }
  return s.centers.map((c) => {
    const team = s.members.filter((m) => m.center_id === c.id);
    const head = team.find((m) => m.role === 'center_supervisor' && !m.amir_group_id);
    return {
      id: c.id, name: c.name, code: c.code, country: c.country_code, currency: c.currency, online: c.is_online, active: c.active,
      supervisor: (head?.profiles as { full_name?: string } | null | undefined)?.full_name ?? (head ? '—' : ''),
      hifz: groups.get(`hifz:${c.id}`) ?? 0,
      hifzStudents: students.get(`hifz:${c.id}`)?.size ?? 0,
      courses: groups.get(`course:${c.id}`) ?? 0,
      courseStudents: students.get(`course:${c.id}`)?.size ?? 0,
      staff: team.length,
      canAssign: s.canAssign(c.id),
    };
  });
}

/** حدود الفترة من تاريخ اليوم (YYYY-MM-DD) */
export function periodRange(period: Period, today: string): { from: string; to: string } {
  if (period === 'current') return { from: `${today.slice(0, 7)}-01`, to: today };
  const [y, m] = today.split('-').map(Number) as [number, number];
  const iso = (d: Date) => d.toISOString().slice(0, 10);
  return { from: iso(new Date(Date.UTC(y, m - 2, 1))), to: iso(new Date(Date.UTC(y, m - 1, 0))) };
}

export type StatsMap = Record<string, PeriodStats>;
export const statsMap = (data: unknown): StatsMap => Object.fromEntries((((data as { centers?: PeriodStats[] } | null)?.centers) ?? []).map((r) => [r.id, r]));

/** نسبة الحضور؛ null حين لم يُرصد حضور */
export const attendancePct = (s: PeriodStats | undefined): number | null => (s && s.att_total > 0 ? Math.round((s.att_present / s.att_total) * 100) : null);

/** لم يُرصد حضور في أي مركز (أول الشهر): سطر واحد بدل تنبيه بكل المراكز */
export function nothingRecorded(rows: CenterRow[], stats: StatsMap): boolean {
  const seen = rows.filter((r) => r.active && stats[r.id]);
  return seen.length > 0 && seen.every((r) => attendancePct(stats[r.id]) === null);
}

export const CENTER_NEEDS = [
  ['supervisor', 'بلا مشرف'],
  ['attendance', 'بلا حضور مرصود في الفترة'],
] as const;
export function matchesNeed(r: CenterRow, need: string, stats: StatsMap): boolean {
  if (!need) return true;
  if (!r.active) return false;
  return need === 'supervisor' ? !r.supervisor : !!stats[r.id] && attendancePct(stats[r.id]) === null;
}

export interface CenterFilters { q: string; country: string; type: string; status: string; need: string; period: Period }
export const NO_CENTER_FILTERS: Omit<CenterFilters, 'period'> = { q: '', country: '', type: '', status: '', need: '' };
export const TYPES = [['onsite', 'حضوري'], ['online', 'أونلاين']] as const;
export const STATUSES = [['active', 'نشط'], ['stopped', 'موقوف']] as const;

/** مرشحات الرابط؛ القيمة غير المعروفة تُهمل */
export function centerFiltersFrom(sp: Record<string, string | string[] | undefined>): CenterFilters {
  const get = (k: string) => (typeof sp[k] === 'string' ? (sp[k] as string).trim() : '');
  const oneOf = (k: string, allowed: readonly (readonly [string, string])[]) => (allowed.some(([v]) => v === get(k)) ? get(k) : '');
  return {
    q: get('q'), country: get('country'), type: oneOf('type', TYPES), status: oneOf('status', STATUSES),
    need: oneOf('need', CENTER_NEEDS), period: get('period') === 'previous' ? 'previous' : 'current',
  };
}

export function centersHref(f: CenterFilters): string {
  const q = new URLSearchParams();
  for (const [k, v] of Object.entries(f)) if (v.trim() && v !== 'current') q.set(k, v.trim());
  return q.size ? `/centers?${q.toString()}` : '/centers';
}

export function filterCenters(rows: CenterRow[], f: CenterFilters, stats: StatsMap): CenterRow[] {
  const q = f.q.trim();
  return rows.filter(
    (r) =>
      (!q || arabicIncludes(r.name, q) || arabicIncludes(r.supervisor, q)) &&
      (!f.country || r.country === f.country) &&
      (!f.type || r.online === (f.type === 'online')) &&
      (!f.status || r.active === (f.status === 'active')) &&
      matchesNeed(r, f.need, stats),
  );
}

export type CenterSort = 'name' | 'hifz' | 'hifzStudents' | 'courses' | 'courseStudents' | 'staff' | 'attendance' | 'memorized';
/** الموقوف آخراً دائماً، وما لا رقم له بعد ما له رقم في الاتجاهين */
export function sortCenters(rows: CenterRow[], key: CenterSort, desc: boolean, stats: StatsMap): CenterRow[] {
  const value = (r: CenterRow): number | null =>
    key === 'attendance' ? attendancePct(stats[r.id]) : key === 'memorized' ? (stats[r.id]?.new_quarters || null) : key === 'name' ? null : r[key];
  const byName = (a: CenterRow, b: CenterRow) => a.name.localeCompare(b.name, 'ar', { numeric: true });
  return [...rows].sort((a, b) => {
    if (a.active !== b.active) return a.active ? -1 : 1;
    if (key === 'name') return desc ? byName(b, a) : byName(a, b);
    const x = value(a);
    const y = value(b);
    if (x === null || y === null) return Number(x === null) - Number(y === null) || byName(a, b);
    return (desc ? y - x : x - y) || byName(a, b);
  });
}

export const countriesOf = (rows: CenterRow[]): [string, string][] =>
  [...new Set(rows.map((r) => r.country))].map((c): [string, string] => [c, countryName(c)]).sort((a, b) => a[1].localeCompare(b[1], 'ar'));

export const studentsWord = (n: number) => countAr(n, 'طالب', 'طالبان', 'طلاب', 'طالباً');
export const hifzWord = (n: number) => (n === 1 ? 'حلقة واحدة' : countAr(n, 'حلقة', 'حلقتان', 'حلقات', 'حلقة'));
export const coursesWord = (n: number) => (n === 1 ? 'دورة واحدة' : countAr(n, 'دورة', 'دورتان', 'دورات', 'دورة'));
