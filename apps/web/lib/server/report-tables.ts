// شاشات التقارير القابلة للتصدير (D137): لكل شاشة محمِّل يرجع وصف التقرير (TableReport) من فلاتر الشاشة نفسها،
// فيُبنى منه ملف Excel (/reports/table/<key>/excel) ونسخة PDF على ورق الأكاديمية (/table-print/<key>).
// الصلاحية كما في الشاشة: الدوال نفسها (RLS ودوال القاعدة) تحدد النطاق، ومن لا يحق له الشاشة يرجع null.
import type { SupabaseClient } from '@supabase/supabase-js';
import { monthOf } from '@/app/(app)/attendance/parts';
import { CATEGORIES, topOf, type ProgramsOff } from '@/lib/leaderboard';
import { can, isAttendanceManager, type MeFull } from '@/lib/me';
import { formatQuarters } from '@/lib/quarters';
import { buildInactiveReport, parseUsage, type InactiveResult } from '@/lib/reports/inactive-users';
import { rate, slashDate, type ReportSection, type TableReport } from '@/lib/reports/table-report';
import { UUID_RE } from '@/lib/uuid';
import { formatAyah, formatMemorized, formatPhone } from '@/lib/reports/circle-export';
import { createAdminClient } from './admin-client';
import { inViewAs } from '@/lib/supabase/server';
import { decryptPii } from './pii';
import { inScope, roleScope } from './role-scope';
import { loadTeacherRegister } from './teacher-attendance';

type Params = Record<string, string | undefined>;
type Loader = (supabase: SupabaseClient, me: MeFull, sp: Params) => Promise<TableReport | null>;

const isDate = (s?: string) => !!s && /^\d{4}-\d{2}-\d{2}$/.test(s);
const num = (n: number) => Math.round(Number(n) * 100) / 100;
const period = (from: string, to: string): [string, string] => ['الفترة', `من ${slashDate(from)} إلى ${slashDate(to)}`];

/** رأس عمود اليوم: رقمه ثم اسمه كاملاً، ويُكتب عمودياً في الكشفين (D153) */
const DAY_NAME = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];
const dayHead = (d: string) => `${Number(d.slice(8))}\n${DAY_NAME[new Date(`${d}T00:00:00Z`).getUTCDay()]}`;
const dayCols = (n: number) => Array.from({ length: n }, (_, i) => i + 2);
const SYMBOL: Record<string, string> = { present: '✓', late: 'م', absent: 'غ', excused: 'ع', unrecorded: '؟', pending: '…' };
const sym = (s?: string) => (s && SYMBOL[s]) || '–';

// ---- كشف حضور المعلمين ----
const teacherAttendance: Loader = async (supabase, me, sp) => {
  const reg = await loadTeacherRegister(supabase, me, sp);
  if (!reg) return null;
  const days = reg.days;
  const headers = ['م', 'المعلم/ـة', ...days.map(dayHead), 'حاضر', 'غائب', 'بلا\nإقرار', 'نسبة\nالحضور'];
  const groups = new Map<string, typeof reg.rows>();
  for (const r of [...reg.rows].sort((a, b) => a.center_name.localeCompare(b.center_name, 'ar') || a.name.localeCompare(b.name, 'ar'))) {
    groups.set(r.center_name, [...(groups.get(r.center_name) ?? []), r]);
  }
  const sections: ReportSection[] = [...groups].map(([center, list]) => {
    const s = (k: 'present' | 'absent' | 'unrecorded' | 'decided') => list.reduce((n, r) => n + r[k], 0);
    return {
      heading: reg.manager ? center || undefined : undefined,
      headers,
      textCols: [1],
      verticalHeads: dayCols(days.length),
      rows: list.map((r, i) => [i + 1, r.name, ...days.map((d) => (r.cells[d] === 'not_due' ? '–' : sym(r.cells[d]))), r.present, r.absent, r.unrecorded, rate(r.present, r.decided)]),
      total: { label: reg.manager ? `المجموع: ${list.length} معلم/ـة` : 'المجموع', span: 2 + days.length, values: [s('present'), s('absent'), s('unrecorded'), rate(s('present'), s('decided'))] },
    };
  });
  const scope = [reg.centerName ?? (reg.manager ? 'كل المراكز' : ''), reg.type === 'hifz' ? 'التحفيظ' : reg.type === 'course' ? 'الدورات' : ''].filter(Boolean).join(' · ');
  return {
    title: reg.manager ? 'كشف حضور المعلمين' : 'سجل حضوري',
    file: `كشف-حضور-المعلمين-${reg.month.key}`,
    meta: [['الشهر', reg.month.label], ...(scope ? [['النطاق', scope] as [string, string]] : []), ...(reg.manager ? [['نسبة الحضور', reg.overall === null ? '—' : `${reg.overall}%`] as [string, string]] : [])],
    note: 'الرموز: ✓ حاضر، غ غائب، ع معذور، ؟ بلا إقرار (لم يُحسم)، – ليس يوم عمل.',
    landscape: true,
    sections: sections.length ? sections : [{ headers, rows: [], empty: 'لا معلمين في هذا النطاق.' }],
  };
};

// ---- كشف حضور الطلاب (حلقة واحدة) ----
const studentAttendance: Loader = async (supabase, me, sp) => {
  const isTeacher = me.memberships.some((m) => m.role === 'teacher');
  if (!isAttendanceManager(me) ? !isTeacher : !can(me, 'attendance.read')) return null;
  if (!sp.circle || !UUID_RE.test(sp.circle)) return null;
  const month = monthOf(sp.m);
  const { data: circle } = await supabase.from('circles').select('id, name, type, centers(name)').eq('id', sp.circle).maybeSingle();
  if (!circle) return null;
  const { data, error } = await supabase.rpc('student_attendance_register', { p_circle: circle.id, p_month: month.first });
  if (error) throw new Error(error.message);
  const reg = data as { days: { date: string; cancelled: boolean }[]; students: { name: string; cells: Record<string, string> }[] };
  const days = reg.days;
  const rows = reg.students.map((s) => {
    const vals = days.map((d) => s.cells[d.date]);
    const c = (st: string) => vals.filter((v) => v === st).length;
    const present = c('present') + c('late');
    return { name: s.name, cells: s.cells, present, absent: c('absent'), total: present + c('absent') + c('excused') };
  });
  const headers = ['م', 'الطالب/ـة', ...days.map((d) => dayHead(d.date)), 'حاضر', 'غائب', 'نسبة\nالحضور'];
  const sum = (k: 'present' | 'absent' | 'total') => rows.reduce((n, r) => n + r[k], 0);
  const cancelled = days.filter((d) => d.cancelled).map((d) => Number(d.date.slice(8)));
  return {
    title: 'كشف حضور الطلاب',
    file: `كشف-حضور-الطلاب-${circle.name}-${month.key}`,
    meta: [
      [circle.type === 'hifz' ? 'الحلقة' : 'الدورة', circle.name],
      ['المركز', (circle.centers as unknown as { name: string } | null)?.name ?? '—'],
      ['الشهر', month.label],
    ],
    note: `الرموز: ✓ حاضر، م متأخر، غ غائب، ع معذور، × لم تنعقد${cancelled.length ? ` (أيام ${cancelled.join('، ')})` : ''}.`,
    landscape: true,
    sections: [
      {
        headers,
        textCols: [1],
        verticalHeads: dayCols(days.length),
        rows: rows.map((r, i) => [i + 1, r.name, ...days.map((d) => (d.cancelled ? '×' : sym(r.cells[d.date]))), r.present, r.absent, rate(r.present, r.total)]),
        total: rows.length
          ? { label: 'الحاضرون', span: 2, values: [...days.map((d) => rows.filter((r) => r.cells[d.date] === 'present' || r.cells[d.date] === 'late').length), sum('present'), sum('absent'), rate(sum('present'), sum('total'))] }
          : undefined,
        empty: 'لا طلاب مسجَّلون في هذه الحلقة في الشهر.',
      },
    ],
  };
};

// ---- لوحة الأوائل ----
interface LeaderRow {
  name: string;
  center: string;
  program: string | null;
  new_pages: number;
  review_pages: number;
  reading_pages: number;
  tathbeet_pages: number;
  sessions: number;
  attendance_days: number;
  score: number;
}

const leaderboard: Loader = async (supabase, me, sp) => {
  const rs = await roleScope(supabase, me);
  const { data: progRows } = await supabase.from('hifz_programs').select('code, name').is('course_program_id', null).order('position');
  const programs = new Map(((progRows ?? []) as { code: string; name: string }[]).map((p) => [p.code, p.name]));
  const program = sp.program && programs.has(sp.program) ? sp.program : null;
  let center = sp.center && UUID_RE.test(sp.center) ? sp.center : null;
  let circleP = sp.circle && UUID_RE.test(sp.circle) ? sp.circle : null;
  if (rs?.circles) circleP = rs.circles.find((c) => c.id === circleP)?.id ?? rs.circles[0]?.id ?? null;
  if (rs?.centerIds) center = center && rs.centerIds.includes(center) ? center : rs.centerIds[0] ?? null;
  const { data, error } = await supabase.rpc('get_leaderboard', { p_from: isDate(sp.from) ? sp.from : null, p_to: isDate(sp.to) ? sp.to : null, p_center: center, p_program: program, p_circle: circleP });
  if (error) throw new Error(error.message);
  // D165: المعلم لوحته لحلقته
  const res = data as { from: string; to: string; rows: LeaderRow[]; circles: { id: string; name: string }[] | null; circle: string | null; programs_off?: ProgramsOff };
  const circleName = (rs?.circles ?? res.circles)?.find((c) => c.id === (rs?.circles ? circleP : res.circle))?.name ?? null;
  const rows = res.rows;
  const centerName = center ? (await supabase.from('centers').select('name').eq('id', center).maybeSingle()).data?.name : null;
  // البرامج المعطَّلة في كل مقارنة لا تدخلها (D185 (9))
  const top = (c: (typeof CATEGORIES)[number]): ReportSection => ({
    heading: c.title,
    headers: ['الترتيب', 'الطالب/ـة', 'المركز', c.exportUnit],
    textCols: [1, 2],
    rows: topOf(rows, c.key, res.programs_off).map((r, i) => [i + 1, r.name, r.center, num(r[c.key])]),
    empty: 'لا بيانات في هذه الفترة.',
  });
  return {
    title: 'لوحة الأوائل',
    file: `لوحة-الأوائل-${res.from}-${res.to}`,
    meta: [period(res.from, res.to), circleName ? ['الحلقة', circleName] : ['المركز', centerName ?? 'كل المراكز'], ['البرنامج', program ? programs.get(program)! : 'كل البرامج']],
    sections: [
      ...CATEGORIES.map(top),
      {
        heading: 'الترتيب الكامل',
        headers: ['م', 'الطالب/ـة', 'المركز', 'البرنامج', 'حفظ', 'مراجعة', 'قراءة', 'تثبيت', 'أيام\nالحضور', 'النقاط'],
        textCols: [1, 2],
        rows: rows.map((r, i) => [i + 1, r.name, r.center, r.program ? (programs.get(r.program) ?? r.program) : '—', num(r.new_pages), num(r.review_pages), num(r.reading_pages), num(r.tathbeet_pages), r.attendance_days, num(r.score)]),
        empty: 'لا بيانات في هذه الفترة.',
      },
    ],
  };
};

// ---- مقاييس الحفظ والحضور ----
interface MetricRow {
  circle_id: string;
  center_id: string;
  circle: string;
  type: string;
  center: string;
  students: number;
  active_students: number;
  new_quarters: number;
  review_quarters: number;
  att_base: number;
  att_present: number;
  juz_completed: number;
  khatm_students: number;
}

const metrics: Loader = async (supabase, me, sp) => {
  const { data, error } = await supabase.rpc('stats_metrics', { p_from: isDate(sp.from) ? sp.from : null, p_to: isDate(sp.to) ? sp.to : null, p_center: null });
  if (error) throw new Error(error.message);
  const res = data as { from: string; to: string; circles: MetricRow[] };
  res.circles = inScope(res.circles, await roleScope(supabase, me));
  const headers = ['الحلقة', 'النوع', 'المسجَّلون', 'عملوا في\nالفترة', 'الحفظ', 'المراجعة', 'الحفظ لكل\nطالب', 'الحضور', 'أجزاء\nأُتمّت', 'الخاتمون'];
  const values = (l: MetricRow[]) => {
    const s = (k: keyof MetricRow) => l.reduce((a, r) => a + (r[k] as number), 0);
    return [s('students'), s('active_students'), formatQuarters(s('new_quarters')), formatQuarters(s('review_quarters')), s('students') ? formatQuarters(s('new_quarters') / s('students')) : '—', rate(s('att_present'), s('att_base')), s('juz_completed'), s('khatm_students')];
  };
  const groups = new Map<string, MetricRow[]>();
  for (const r of res.circles) groups.set(r.center, [...(groups.get(r.center) ?? []), r]);
  const sections: ReportSection[] = [...groups].map(([center, list]) => ({
    heading: center,
    headers,
    textCols: [0],
    rows: list.map((r) => [r.circle, r.type === 'hifz' ? 'تحفيظ' : 'دورة', ...values([r])]),
    total: { label: 'مجموع المركز', span: 2, values: values(list) },
  }));
  if (groups.size > 1) sections.push({ heading: 'مجموع الأكاديمية', headers, rows: [], total: { label: 'مجموع الأكاديمية', span: 2, values: values(res.circles) } });
  return {
    title: 'مقاييس الحفظ والحضور',
    file: `مقاييس-الحفظ-والحضور-${res.from}-${res.to}`,
    meta: [period(res.from, res.to)],
    note: 'الحفظ والمراجعة بالصفحات من المقدار المعتمد، والحضور دون المعذورين. الخاتمون: من أتمّ الأجزاء الثلاثين حتى نهاية الفترة.',
    sections: sections.length ? sections : [{ headers, rows: [], empty: 'لا حلقات في نطاق صلاحيتك.' }],
  };
};

// ---- كشف بيانات طلاب الحلقة (D194، spec/82) ----
interface RosterRow {
  profile_id: string;
  name: string;
  program: string | null;
  national_id_last4: string | null;
  birth_date: string | null;
  guardian_phone: string | null;
  memorized_juz: number | null;
  completed_quran: boolean;
  joined_at: string | null;
  direction: 'asc' | 'desc' | null;
  last_idx: number | null;
  plan_quarters: number | null;
  ahkam_courses: string[];
  other_courses: boolean;
  enrolled_courses: string[];
}

/** الهويات المشفرة للحلقة دفعة واحدة (قراءة جماعية مسجَّلة)، فُكّت في الخادم؛ وإن تعذّر الفك يبقى آخر 4 أرقام */
async function rosterNationalIds(supabase: SupabaseClient, actorId: string, circle: string): Promise<Map<string, string>> {
  const out = new Map<string, string>();
  // «عرض ك»: لا قراءة هويات تُسجَّل باسم الموظف المعروض؛ يبقى آخر 4 أرقام
  if (await inViewAs()) return out;
  try {
    const { data, error } = await createAdminClient().rpc('admin_fetch_circle_national_ids', { p_actor: actorId, p_circle: circle });
    if (error) throw new Error(error.message);
    for (const r of (data ?? []) as { person: string; token: string }[]) out.set(r.person, decryptPii(r.token));
  } catch (e) {
    console.error('[national-id] تعذّر فك هويات الحلقة', e instanceof Error ? e.message : e);
  }
  void supabase;
  return out;
}

const studentsRoster: Loader = async (supabase, me, sp) => {
  if (!sp.circle || !UUID_RE.test(sp.circle)) return null;
  const { data: circle } = await supabase.from('circles').select('id, name, type, centers(name)').eq('id', sp.circle).maybeSingle();
  if (!circle) return null;
  const { data, error } = await supabase.rpc('circle_students_roster', { p_circle: circle.id });
  if (error) {
    if (error.message === 'forbidden') return null;
    throw new Error(error.message);
  }
  const rows = (data ?? []) as RosterRow[];
  const ids = await rosterNationalIds(supabase, me.profile.id, circle.id);
  const headers = ['م', 'الاسم', 'البرنامج\nالفرعي', 'رقم الهوية', 'تاريخ\nالميلاد', 'رقم\nولي الأمر', 'عدد\nالأجزاء', 'تاريخ\nالالتحاق', 'اتجاه\nالحفظ', 'آخر\nسورة', 'خطة\nالشهر', 'الدورات'];
  const courses = (r: RosterRow) => [...r.ahkam_courses, ...(r.other_courses ? ['أخرى'] : []), ...r.enrolled_courses].join('، ') || '—';
  const centers = circle.centers as unknown as { name: string } | null;
  const today = new Date().toISOString().slice(0, 10);
  return {
    title: 'كشف بيانات الطلاب',
    file: `كشف-بيانات-الطلاب-${circle.name}`.replace(/[\/:*?"<>|]+/g, '-'),
    meta: [['الحلقة', circle.name], ...(centers?.name ? [['المركز', centers.name] as [string, string]] : []), ['عدد الطلاب', String(rows.length)], ['التاريخ', slashDate(today)]],
    note: 'بيانات سرية: تتضمن رقم الهوية ورقم ولي الأمر، فلا تُتداول خارج الأكاديمية.',
    landscape: true,
    sections: [
      {
        headers,
        textCols: [1, 11],
        rows: rows.map((r, i) => [
          i + 1,
          r.name,
          r.program ?? '—',
          ids.get(r.profile_id) ?? r.national_id_last4 ?? '—',
          slashDate(r.birth_date),
          formatPhone(r.guardian_phone),
          formatMemorized({ memorized_juz: r.memorized_juz, completed_quran: r.completed_quran }),
          slashDate(r.joined_at),
          r.direction === 'desc' ? 'من الناس إلى الفاتحة' : r.direction === 'asc' ? 'من الفاتحة إلى الناس' : '—',
          r.last_idx == null ? '—' : formatAyah(r.last_idx),
          r.plan_quarters == null ? '—' : formatQuarters(r.plan_quarters),
          courses(r),
        ]),
        empty: 'لا طلاب نشطين في هذه الحلقة.',
      },
    ],
  };
};

// ---- من لم يستخدم الموقع (D267، spec/112): صلاحية audit.read تفرضها الدالة؛ ومن لا يملكها يرجع null ----
const inactiveUsers: Loader = async (supabase, me, sp) => {
  if (!can(me, 'audit.read')) return null;
  const { data, error } = await supabase.rpc('inactive_users_report', {
    p_from: isDate(sp.from) ? sp.from : null,
    p_to: isDate(sp.to) ? sp.to : null,
    p_center: sp.center && UUID_RE.test(sp.center) ? sp.center : null,
    p_role: sp.role || null,
  });
  if (error) throw new Error(error.message);
  return buildInactiveReport(data as InactiveResult, parseUsage(sp.usage));
};

export const REPORT_TABLES: Record<string, Loader> = {
  'inactive-users': inactiveUsers,
  'teacher-attendance': teacherAttendance,
  'student-attendance': studentAttendance,
  leaderboard,
  metrics,
  'students-roster': studentsRoster,
};
