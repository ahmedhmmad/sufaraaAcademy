// خريطة «متابعة التسجيل» (spec/103): تجميع أيام circle_recording_report إلى أعمدة (7 أيام / 4 أسابيع / 4 أشهر) وتحديد اللون.
// التواريخ نصوص YYYY-MM-DD وحسابها بتوقيت UTC فقط، فلا تتأثر بمنطقة المتصفح.

export type GridMode = 'day' | 'week' | 'month';
export type Tone = 'ok' | 'warn' | 'bad' | 'none';

export interface DayRow {
  day: string;
  enrolled: number;
  recorded: number;
  no_session: boolean;
}

export interface CircleRow {
  circle_id: string;
  circle: string;
  kind: 'hifz' | 'course';
  center_id: string;
  center: string;
  weekly: boolean;
  weekly_overdue_days: number | null;
  days: DayRow[];
}

/** label: التاريخ (اليومي والأسبوعي: أول يوم) أو YYYY-MM (الشهري)، والعرض بالعربية على الصفحة */
export interface Bucket {
  label: string;
  from: string;
  to: string;
}

export interface Cell {
  recorded: number;
  enrolled: number;
  sessions: number;
  tone: Tone;
}

const DAY_MS = 86_400_000;
const parse = (s: string) => Date.parse(`${s}T00:00:00Z`);
const fmt = (ms: number) => new Date(ms).toISOString().slice(0, 10);
const addDays = (s: string, n: number) => fmt(parse(s) + n * DAY_MS);
const monthStart = (s: string, back: number) => {
  const d = new Date(parse(s));
  return fmt(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() - back, 1));
};
const monthEnd = (start: string) => {
  const d = new Date(parse(start));
  return fmt(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + 1, 0));
};

export function periodFor(mode: GridMode, end: string): { from: string; to: string; buckets: Bucket[] } {
  let buckets: Bucket[];
  if (mode === 'day') {
    buckets = Array.from({ length: 7 }, (_, i) => {
      const d = addDays(end, i - 6);
      return { label: d, from: d, to: d };
    });
  } else if (mode === 'week') {
    buckets = Array.from({ length: 4 }, (_, i) => {
      const to = addDays(end, (i - 3) * 7);
      const from = addDays(to, -6);
      return { label: from, from, to };
    });
  } else {
    buckets = Array.from({ length: 4 }, (_, i) => {
      const from = monthStart(end, 3 - i);
      return { label: from.slice(0, 7), from, to: i === 3 ? end : monthEnd(from) };
    });
  }
  return { from: buckets[0]!.from, to: buckets[buckets.length - 1]!.to, buckets };
}

/** الأخضر عند 80% فأكثر، والبرتقالي لما دونه، والأحمر عند الصفر، ولا لون بلا حصة أو بلا منضمّين */
export function toneFor(recorded: number, enrolled: number, sessions: number): Tone {
  if (sessions === 0 || enrolled === 0) return 'none';
  if (recorded === 0) return 'bad';
  return recorded / enrolled >= 0.8 ? 'ok' : 'warn';
}

export function buildGrid(rows: CircleRow[], mode: GridMode, end: string) {
  const { buckets } = periodFor(mode, end);
  return {
    buckets,
    rows: rows.map((circle) => ({
      circle,
      cells: buckets.map((b): Cell => {
        let recorded = 0;
        let enrolled = 0;
        let sessions = 0;
        for (const d of circle.days) {
          if (d.no_session || d.day < b.from || d.day > b.to) continue;
          recorded += d.recorded;
          enrolled += d.enrolled;
          sessions += 1;
        }
        return { recorded, enrolled, sessions, tone: toneFor(recorded, enrolled, sessions) };
      }),
    })),
  };
}

export interface TeacherRef {
  id: string;
  name: string;
}

export interface TeacherRank {
  rank: number;
  id: string;
  name: string;
  circles: number;
  recorded: number;
  enrolled: number;
  /** أيام الحصص التي سجّل فيها */
  sessions: number;
  /** أيام حصص وفيها منضمّون ولم يُسجَّل لأحد */
  missedDays: number;
}

/**
 * ترتيب المعلمين بنسبة الالتزام: Σ المسجَّل ÷ Σ المنضمّين في أيام الحصص فقط ضمن [from, to] (يُجمع البسط والمقام قبل القسمة).
 * ما بلا حصص أو بلا منضمّين أو بلا معلم لا يدخل. التعادل: الأكثر تسجيلاً ثم الاسم؛ والمتعادل تماماً بنسبته وعدده يشترك في المرتبة.
 */
export function rankTeachers(rows: CircleRow[], teachersByCircle: Record<string, TeacherRef[]>, from: string, to: string): TeacherRank[] {
  const acc = new Map<string, Omit<TeacherRank, 'rank'>>();
  for (const c of rows) {
    const teachers = teachersByCircle[c.circle_id] ?? [];
    if (!teachers.length) continue;
    let recorded = 0;
    let enrolled = 0;
    let sessions = 0;
    let missedDays = 0;
    for (const d of c.days) {
      if (d.no_session || d.enrolled === 0 || d.day < from || d.day > to) continue;
      recorded += d.recorded;
      enrolled += d.enrolled;
      sessions += 1;
      if (d.recorded === 0) missedDays += 1;
    }
    if (sessions === 0) continue;
    for (const t of teachers) {
      const a = acc.get(t.id) ?? { id: t.id, name: t.name, circles: 0, recorded: 0, enrolled: 0, sessions: 0, missedDays: 0 };
      a.circles += 1;
      a.recorded += recorded;
      a.enrolled += enrolled;
      a.sessions += sessions;
      a.missedDays += missedDays;
      acc.set(t.id, a);
    }
  }
  const list = [...acc.values()].sort(
    (x, y) => y.recorded * x.enrolled - x.recorded * y.enrolled || y.recorded - x.recorded || x.name.localeCompare(y.name, 'ar'),
  );
  return list.map((t, i) => {
    const p = list[i - 1];
    const same = p && p.recorded * t.enrolled === t.recorded * p.enrolled && p.recorded === t.recorded;
    return { ...t, rank: same ? 0 : i + 1 };
  }).reduce<TeacherRank[]>((out, t) => [...out, { ...t, rank: t.rank || out[out.length - 1]!.rank }], []);
}

export const MAX_RANGE_DAYS = 125;

/** فترة حرة بين تاريخين لترتيب المعلمين: الافتراضي آخر 7 أيام؛ وغير الصالح (من بعد إلى، أو فوق الحد) يُرجع error والفترة الافتراضية. */
export function rangeFor(fromParam: string | undefined, toParam: string | undefined, today: string): { from: string; to: string; error: 'order' | 'too_long' | null } {
  const ok = (s?: string) => !!s && /^\d{4}-\d{2}-\d{2}$/.test(s) && !Number.isNaN(parse(s));
  const to = ok(toParam) ? (toParam as string) : today;
  const from = ok(fromParam) ? (fromParam as string) : addDays(to, -6);
  if (from > to) return { from: addDays(to, -6), to, error: 'order' };
  if ((parse(to) - parse(from)) / DAY_MS + 1 > MAX_RANGE_DAYS) return { from: addDays(to, -6), to, error: 'too_long' };
  return { from, to, error: null };
}
