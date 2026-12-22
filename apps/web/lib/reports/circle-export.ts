// تقرير الحلقة/الدورة الشهري (D80): البيانات من get_circle_month_export، وتحويلها إلى قيم العرض الموحدة
// التي يستعملها ملف Excel ونسخة PDF معاً (فلا يختلف المخرجان).
import { positionOf } from '@/lib/quran';
import { derivedMemorizedJuz, formatEnd, parseNotesRange } from './notes-range';
import type { MonthActivity } from '@/lib/activities';

export interface CircleExportRow {
  student_id: string;
  name: string;
  birth_date: string | null;
  new_quarters: number;
  review_quarters: number;
  from_idx: number | null;
  to_idx: number | null;
  memorized_juz: number | null;
  completed_quran: boolean;
  attendance_days: number;
  absence_days: number;
  /** سورة القراءة الحالية من سجل المتابعة (D122، الدورات) */
  current_surah?: string | null;
  notes: string | null;
  program?: string | null;
  /** اسم برنامج التحفيظ وطريقة قياسه وكتابه (D128) */
  program_info?: { name: string; measure: 'quran' | 'book' | 'pages'; book_title: string | null; book_pages: number | null } | null;
  reading_from?: number | null;
  reading_to?: number | null;
  program_pages?: number;
  program_percent?: number | null;
  /** نطاق التثبيت في الشهر (D200): موضع أول بداية وآخر نهاية */
  tathbeet_from_idx?: number | null;
  tathbeet_to_idx?: number | null;
  /** حال الطالب في الحلقة هذا الشهر (D189): كيف دخلها وكيف خرج منها، والمكان (اسم الحلقة أو المركز) */
  membership?: Membership | null;
  /** حالة التسجيل في آخر الشهر (D243): regular | paused/temporary | paused/intermittent | lapsed */
  state?: string | null;
}

export type MemberIn = 'continuing' | 'joined' | 'new' | 'from_circle' | 'from_center' | 'returning';
export type MemberOut = 'transferred' | 'left';
export interface Membership { in: MemberIn | null; from: string | null; out: MemberOut | null; to: string | null }
/** ملخص حركة الحلقة في الشهر (D189) */
export interface Movement {
  start: number; new: number; from_circle: number; from_center: number; returning: number;
  transferred: number; left: number; end: number; prev: number; retained: number; studied_elsewhere: number;
  /** D243: من طلاب آخر الشهر: المتوقفون (إجازة أو متقطّع) والمنقطعون */
  paused?: number; lapsed?: number;
}

/** D246: نشاط يومي في ملخص الشهر: «الحلقة كلها» مرة واحدة، أو الطالب باسمه */
export interface DayActivity {
  date: string;
  text: string;
  who: string;
  count: number;
  circle: boolean;
}

export interface CircleExport {
  period: string;
  period_end: string;
  circle: {
    /** كود الدورة في الكتالوج والكود الفرعي في المركز (D114) */
    code?: string | null;
    sub_code?: string | null;
    id: string;
    name: string;
    type: 'hifz' | 'course';
    curriculum: string | null;
    start_date: string | null;
    location: string | null;
    schedule_note: string | null;
  };
  center: { id: string; name: string } | null;
  teacher: { id: string; name: string; whatsapp: string | null } | null;
  report: { id: string; status: string; approved_at: string | null; lessons_done?: string | null; meetings_count?: number | null } | null;
  suggested_meetings?: number;
  /** spec/115: أسابيع الدورة المنتهية في الشهر */
  weeks?: { start: string; end: string; lessons: string; sessions_count: number; surah: string | null }[];
  time: string | null;
  working_days: number;
  /** spec/99: 'rakeeza' = أيام الدوام أيام الحضور المسجَّل من الركيزة، والحضور يُعدّ من سجلات الطالب */
  attendance_source?: 'rakeeza' | 'schedule';
  teacher_absent_days: number | null;
  rows: CircleExportRow[];
  /** فعاليات الشهر المنفَّذة أو التي لم تُنفَّذ (D141): لقطة التقرير المعتمد أو الحالية */
  activities?: MonthActivity[];
  /** D246: «ملخص أنشطة الشهر» من أعمال اليوم، آخر التقرير */
  dayActivities?: DayActivity[];
  movement?: Movement | null;
}

const DASH = '—';

/**
 * رقم الجوال بصيغة 00 الدولية (كما في ورق الأكاديمية: 00201039162430): «+» في أول رقم داخل سطر عربي
 * ينقلب إلى آخره في برامج الجداول، أما 00 فلا.
 */
export function formatPhone(value: string | null | undefined): string {
  const v = (value ?? '').trim();
  if (!v) return DASH;
  return v.startsWith('+') ? `00${v.slice(1).replace(/\D/g, '')}` : v;
}

/** وقت الانعقاد نصاً عربياً لا ينقلب: «16:00–18:00» ← «من 16:00 إلى 18:00» (والنص الحر كما أُدخل) */
export function formatTime(value: string | null | undefined): string {
  const v = (value ?? '').trim();
  if (!v) return DASH;
  return v.replace(/(\d{1,2}:\d{2})\s*[–-]\s*(\d{1,2}:\d{2})/g, 'من $1 إلى $2');
}

/** «تقرير شهر(10) 2026» كما في نموذج الأكاديمية */
export function reportTitle(period: string): string {
  const [y, m] = period.split('-');
  return `تقرير شهر(${Number(m)}) ${y}`;
}

/** 2026-10-05 ← 2026/10/05 */
export function formatDate(d: string | null | undefined): string {
  return d ? d.slice(0, 10).replace(/-/g, '/') : DASH;
}

/** موضع الآية «السورة رقم الآية»: الفاتحة 1 */
export function formatAyah(idx: number | null | undefined): string {
  if (idx == null) return DASH;
  const p = positionOf(idx);
  return p ? `${p.surah.name} ${p.ayah}` : DASH;
}

/** الأرباع إلى صفحات رقماً (للعمود الرقمي في Excel) */
export function quartersToPages(q: number): number {
  return q / 4;
}

/** الحفظ بالكامل: «القرآن كاملاً» أو «7 أجزاء» */
export function formatMemorized(row: Pick<CircleExportRow, 'memorized_juz' | 'completed_quran'>): string {
  if (row.completed_quran) return 'القرآن كاملاً';
  const n = row.memorized_juz;
  if (!n) return DASH;
  if (n === 1) return 'جزء واحد';
  if (n === 2) return 'جزءان';
  if (n <= 10) return `${n} أجزاء`;
  return `${n} جزءاً`;
}

export interface HeaderField {
  label: string;
  value: string;
}

/**
 * حقول الترويسة: عمودان (يمين ويسار) كما في النموذج.
 * التحفيظ: المحفظ، رقم الواتساب، وقت التحفيظ | أيام الغياب، عدد أيام الدوام، اسم المركز.
 * الدورة: المعلم، اسم الدورة، وقت الدورة | الكتاب المقرر، عدد أيام الدوام، اسم المركز، تاريخ بداية الدورة
 * (ورقم الواتساب ينزل إلى أسفل الصفحة: footerFields).
 */
export function headerFields(d: CircleExport): { right: HeaderField[]; left: HeaderField[] } {
  const base = baseHeaderFields(d);
  // ملخص الشهر (D108) يظهر حين يُدخل: عدد اللقاءات في العمود الأيسر، والأنشطة والإنجازات في الأيمن
  // وما لم يُدخل يؤخذ من أسابيع الدورة (spec/115)
  const weeks = d.weeks ?? [];
  const meetings = d.report?.meetings_count ?? (weeks.length ? d.suggested_meetings : null);
  const lessons = d.report?.lessons_done?.trim() || weeks.map((w) => w.lessons.trim()).join('\n');
  // كود الدورة لا يظهر في التقارير المطبوعة والمصدَّرة (أمر المالك 2026-11-17): للشاشات فقط
  return {
    right: lessons ? [...base.right, { label: 'الأنشطة والإنجازات', value: lessons.replace(/\s*\n+\s*/g, '، ') }] : base.right,
    left: meetings != null ? [...base.left, { label: 'عدد اللقاءات', value: String(meetings) }] : base.left,
  };
}

function baseHeaderFields(d: CircleExport): { right: HeaderField[]; left: HeaderField[] } {
  const teacher = d.teacher?.name ?? DASH;
  const time = formatTime(d.time);
  const center = d.center?.name ?? DASH;
  const days = String(d.working_days);
  if (d.circle.type === 'course') {
    return {
      right: [
        { label: 'اسم المعلم/ـة', value: teacher },
        { label: 'اسم الدورة', value: d.circle.name },
        { label: 'وقت الدورة', value: time },
      ],
      left: [
        // كتاب الدورة المعتمد (D142) إن ضُبط، وإلا المنهج القديم
        { label: 'الكتاب المقرر', value: courseBookLabel(d) ?? d.circle.curriculum ?? DASH },
        { label: 'عدد أيام الدوام', value: days },
        { label: 'اسم المركز', value: center },
        { label: 'تاريخ بداية الدورة', value: formatDate(d.circle.start_date) },
      ],
    };
  }
  return {
    right: [
      { label: 'اسم المحفظ/ـة', value: teacher },
      { label: 'رقم الواتساب', value: formatPhone(d.teacher?.whatsapp) },
      { label: 'وقت التحفيظ', value: time },
    ],
    left: [
      { label: 'أيام الغياب', value: d.teacher_absent_days == null ? DASH : String(d.teacher_absent_days) },
      { label: 'عدد أيام الدوام', value: days },
      { label: 'اسم المركز', value: center },
    ],
  };
}

/** ما ينزل أسفل الصفحة (الدورة: رقم واتساب المعلم) */
export function footerFields(d: CircleExport): HeaderField[] {
  return d.circle.type === 'course' ? [{ label: 'رقم الواتساب', value: formatPhone(d.teacher?.whatsapp) }] : [];
}

const PROGRAM_NAME: Record<string, string> = { hifz: 'تحفيظ', arabic_reading: 'قراءة عربية', tathbeet: 'تثبيت القرآن الكريم' };

/**
 * صف التحفيظ بقيم العرض (D104). القراءة العربية بصفحات الكتاب (42)، والتثبيت بصفحات حرة ونسبة من القرآن.
 * الحضور = أيام الدوام − أيام الغياب (لا عدّ الأيام المسجَّل حضورها). ونطاق الحفظ المكتوب في الملاحظات
 * يُنقل إلى عمودَي «من» و«إلى» إن لم يُسجَّل موضع الآيات، وتبقى بقية الملاحظة.
 */
/** أيام الدوام التي يُطرح منها الغياب؛ null لحلقة الركيزة فيُعدّ حضور الطالب الفعلي (spec/99) */
export function sheetWorkingDays(d: Pick<CircleExport, 'working_days' | 'attendance_source'>): number | null {
  return d.attendance_source === 'rakeeza' ? null : d.working_days;
}

export function hifzCells(r: CircleExportRow, workingDays: number | null = null) {
  const program = r.program_info?.name ?? PROGRAM_NAME[r.program ?? 'hifz'] ?? 'تحفيظ';
  const measure = r.program_info?.measure ?? (r.program === 'arabic_reading' ? 'book' : r.program === 'tathbeet' ? 'pages' : 'quran');
  const pct = r.program_percent == null ? null : Math.round(r.program_percent * 10) / 10;
  const attendance = r.attendance_days;
  const base = { name: nameWithMark(r), program, attendance, notes: r.notes ?? '' };
  if (measure === 'book') {
    return { ...base, from: r.reading_from ? `صفحة ${r.reading_from}` : DASH, to: r.reading_to ? `صفحة ${r.reading_to}` : DASH, pages: r.program_pages ?? 0, review: 0, memorized: pct == null ? DASH : `${pct}% من الكتاب` };
  }
  if (measure === 'pages') {
    // نطاق التثبيت (D200): أول آية بداية وآخر آية نهاية في الشهر، و«—» لما سُجّل بالصفحات وحدها
    return { ...base, from: formatAyah(r.tathbeet_from_idx), to: formatAyah(r.tathbeet_to_idx), pages: r.program_pages ?? 0, review: 0, memorized: pct == null ? DASH : `${pct}% من القرآن` };
  }
  const nr = parseNotesRange(r.notes);
  const hasPos = r.from_idx != null || r.to_idx != null;
  let from = formatAyah(r.from_idx);
  let to = formatAyah(r.to_idx);
  if (!hasPos && nr?.to.surah) {
    from = formatEnd(nr.from) || DASH;
    to = formatEnd(nr.to) || DASH;
  }
  // تقارير قديمة لصفحات كتاب القراءة العربية مكتوبة في الملاحظات
  if (!hasPos && nr?.readingPages) {
    const p = nr.readingPages;
    return { ...base, program: PROGRAM_NAME.arabic_reading!, attendance: attendanceOf(r, nr, workingDays), notes: nr.rest, from: `صفحة ${p.from}`, to: `صفحة ${p.to}`, pages: nr.pages ?? Math.max(0, p.to - p.from + 1), review: 0, memorized: DASH };
  }
  let memorized = DASH;
  if (nr?.memorized != null) memorized = nr.memorized > 0 ? formatMemorized({ memorized_juz: nr.memorized, completed_quran: false }) : DASH;
  else {
    memorized = formatMemorized(r);
    if (memorized === DASH && nr) {
      const d = derivedMemorizedJuz(nr);
      if (d != null && d > 0) memorized = formatMemorized({ memorized_juz: d, completed_quran: false });
    }
  }
  return {
    ...base,
    // «المنهج» من تقرير المعلم المستورد يُعرض في عمود البرنامج (حفظ ← تحفيظ)
    program: nr?.curriculum ? (nr.curriculum === 'حفظ' ? 'تحفيظ' : nr.curriculum) : base.program,
    attendance: attendanceOf(r, nr, workingDays),
    notes: nr ? nr.rest : r.notes ?? '',
    from,
    to,
    pages: quartersToPages(r.new_quarters),
    review: quartersToPages(r.review_quarters),
    memorized,
  };
}

/** أيام الحضور: المذكور في ملاحظات التقرير القديم، وإلا أيام الدوام − أيام الغياب، وإلا ما سُجّل حضوره */
function attendanceOf(r: CircleExportRow, nr: ReturnType<typeof parseNotesRange>, workingDays: number | null): number {
  if (nr?.attendance != null) return nr.attendance;
  if (workingDays == null) return r.attendance_days;
  return Math.max(0, workingDays - (nr?.absence ?? r.absence_days));
}

/** أخطاء نطاق الحفظ المكتوب في ملاحظات الصف، ليشير إليها الموقع فيصححها المعلم */
export function rowIssues(notes: string | null | undefined): string[] {
  return parseNotesRange(notes)?.issues ?? [];
}

/** صف الدورة بقيم العرض */
export function courseCells(r: CircleExportRow) {
  return {
    name: nameWithMark(r),
    birth: formatDate(r.birth_date),
    attendance: r.attendance_days,
    absence: r.absence_days,
    surah: r.current_surah?.trim() || DASH,
    /** كتاب الدورة (D142): صفحات الشهر ونسبة الإنجاز من الكتاب كله */
    pages: r.reading_from ? `من ${r.reading_from} إلى ${r.reading_to}` : DASH,
    percent: r.program_percent !== null && r.program_percent !== undefined ? `${Math.round(Number(r.program_percent))}%` : DASH,
  };
}

/** «القراءة العربية (42 صفحة)» من كتاب الدورة المعتمد (D142) */
export function courseBookLabel(d: CircleExport): string | null {
  const b = d.rows.find((r) => r.program_info?.measure === 'book')?.program_info;
  return b?.book_title ? `${b.book_title} (${b.book_pages} صفحة)` : null;
}

/** للدورة كتاب معتمد (D142): يظهر في كشفها عمودا صفحات الشهر والإنجاز */
export function courseHasBook(d: CircleExport): boolean {
  return d.circle.type === 'course' && d.rows.some((r) => r.program_info?.measure === 'book');
}

/** اسم الملف: تقرير-حلقة الفجر-2026-10 */
export function exportFileBase(d: CircleExport): string {
  return `تقرير-${d.circle.name}-${d.period.slice(0, 7)}`.replace(/[\\/:*?"<>|]+/g, '-');
}

/** ?m=2026-10 ← 2026-10-01 (أو null إن لم يكن صالحاً) */
export function monthParam(m: string | null | undefined): string | null {
  if (!m || !/^\d{4}-(0[1-9]|1[0-2])$/.test(m)) return null;
  return `${m}-01`;
}

/**
 * تقسيم الصفوف على صفحات PDF: الأولى تتسع لـ first (فيها الترويسة)، والباقية لـ rest،
 * والأخيرة تترك lastReserve صفوفاً للتوقيعات؛ فإن لم يتسع لها تُضاف صفحة. صفحة واحدة على الأقل.
 */
export function paginate<T>(rows: T[], opts: { first: number; rest: number; lastReserve: number }): T[][] {
  const pages: T[][] = [];
  let i = 0;
  while (i < rows.length) {
    const cap = pages.length === 0 ? opts.first : opts.rest;
    pages.push(rows.slice(i, i + cap));
    i += cap;
  }
  if (!pages.length) return [[]];
  const lastCap = pages.length === 1 ? opts.first : opts.rest;
  const last = pages[pages.length - 1]!;
  if (last.length > lastCap - opts.lastReserve) {
    const keep = lastCap - opts.lastReserve;
    pages[pages.length - 1] = last.slice(0, keep);
    pages.push(last.slice(keep));
  }
  return pages;
}

/** صف فعالية في قسم «الأنشطة والفعاليات» (D141). الملاحظة تُختصر في Excel (الجدول بسطر واحد) وكاملة في صفحة الفعالية */
export function activityCells(a: MonthActivity, maxNote = 0) {
  const note = a.status === 'not_done' ? `لم تُنفَّذ: ${a.reason ?? ''}` : (a.teacher_report ?? '');
  return {
    title: a.title,
    kind: a.kind_ar,
    date: a.date.slice(0, 10).replace(/-/g, '/'),
    attendees: a.status === 'done' && a.attendees !== null ? String(a.attendees) : DASH,
    note: (maxNote && note.length > maxNote ? `${note.slice(0, maxNote - 1)}…` : note) || DASH,
  };
}

/** المكرَّمون في فعاليات الشهر المنفَّذة: الطالب وسبب تكريمه والفعالية */
export function honoreeRows(list: MonthActivity[] = []) {
  return list.filter((a) => a.status === 'done').flatMap((a) => a.honorees.map((h) => ({ name: h.name, reason: h.reason, activity: a.title })));
}

// ── أحوال الطلاب وتشكّل الحلقة (D189، spec/81) ──
// رمز بعد الاسم (بقرار المالك: لا عمود جديد، فقالب D80 لا يتغير) ومفتاح للرموز المستعملة أسفل الجدول.
// المستمر (ومنه الطالب القديم في الأكاديمية الذي بدأ تسجيله هنا هذا الشهر) بلا رمز.
export const MARKS: { key: MemberIn | MemberOut; symbol: string; label: string }[] = [
  { key: 'new', symbol: '★', label: 'جديد في الأكاديمية' },
  { key: 'from_circle', symbol: '▲', label: 'منتقل من حلقة أخرى في المركز' },
  { key: 'from_center', symbol: '◆', label: 'منتقل من مركز آخر' },
  { key: 'returning', symbol: '↻', label: 'عائد إلى الحلقة بعد انقطاع' },
  { key: 'transferred', symbol: '▼', label: 'انتقل منها' },
  { key: 'left', symbol: '✕', label: 'انقطع عنها' },
];
const SYMBOL = new Map(MARKS.map((m) => [m.key, m.symbol]));

// حالة التسجيل في آخر الشهر (D243): رمز بعد الاسم كعلامات D189، لا عمود جديد
export const STATE_MARKS: { key: string; symbol: string; label: string }[] = [
  { key: 'paused/temporary', symbol: '◔', label: 'متوقف (إجازة)' },
  { key: 'paused/intermittent', symbol: '◑', label: 'متوقف (متقطّع)' },
  { key: 'lapsed', symbol: '○', label: 'منقطع' },
];
const STATE_SYMBOL = new Map(STATE_MARKS.map((m) => [m.key, m.symbol]));

/** رموز حال الطالب: الدخول ثم الخروج («★▼» جديد انتقل في الشهر نفسه)، أو نص فارغ */
export function memberMark(r: Pick<CircleExportRow, 'membership'>): string {
  const m = r.membership;
  if (!m) return '';
  return (m.in ? SYMBOL.get(m.in) ?? '' : '') + (m.out ? SYMBOL.get(m.out) ?? '' : '');
}

export function stateMark(r: Pick<CircleExportRow, 'state' | 'membership'>): string {
  // الخارج من الحلقة في الشهر علامته علامة خروجه
  return r.state && !r.membership?.out ? STATE_SYMBOL.get(r.state) ?? '' : '';
}

export function nameWithMark(r: Pick<CircleExportRow, 'name' | 'membership' | 'state'>): string {
  const mark = memberMark(r) + stateMark(r);
  return mark ? `${r.name} ${mark}` : r.name;
}

/** مفتاح الرموز المستعملة في هذا التقرير فقط: «★ جديد في الأكاديمية · ▼ انتقل منها» (فارغ إن لم يُستعمل رمز) */
export function marksLegend(d: Pick<CircleExport, 'rows'>): string {
  const used = new Set(d.rows.flatMap((r) => [r.membership?.in, r.membership?.out]));
  const states = new Set(d.rows.filter((r) => stateMark(r)).map((r) => r.state));
  return [...MARKS.filter((m) => used.has(m.key)), ...STATE_MARKS.filter((m) => states.has(m.key))].map((m) => `${m.symbol} ${m.label}`).join(' · ');
}

/** سطر تشكّل الحلقة: «في أول الشهر 12 · جدد 2 · … · في آخر الشهر 14 · الثبات 92% (11 من 12)»، وnull إن لم يُحسب */
export function movementLine(d: Pick<CircleExport, 'movement'>): string | null {
  const m = d.movement;
  if (!m) return null;
  const parts = [`في أول الشهر ${m.start}`];
  const add = (n: number, label: string) => { if (n) parts.push(`${label} ${n}`); };
  add(m.new, 'جدد');
  add(m.from_circle, 'منتقلون من حلقات المركز');
  add(m.from_center, 'منتقلون من مراكز أخرى');
  add(m.returning, 'عائدون');
  add(m.transferred, 'انتقلوا منها');
  add(m.left, 'انقطعوا');
  parts.push(`في آخر الشهر ${m.end}`);
  if (m.paused) parts.push(`منهم متوقفون ${m.paused}`);
  if (m.lapsed) parts.push(`منهم منقطعون ${m.lapsed}`);
  if (m.prev) parts.push(`الثبات ${Math.round((m.retained / m.prev) * 100)}% (${m.retained} من ${m.prev})`);
  if (m.studied_elsewhere) parts.push(`سبق لهم الدراسة في حلقات أخرى ${m.studied_elsewhere}`);
  return parts.join(' · ');
}

/** من أين جاء المنتقلون وإلى أين ذهبوا: «فلان من حلقة الفجر · فلان إلى مركز ب» (null إن لم يكن نقل) */
export function moversLine(d: Pick<CircleExport, 'rows'>): string | null {
  const out: string[] = [];
  for (const r of d.rows) {
    const m = r.membership;
    if (m?.from && (m.in === 'from_circle' || m.in === 'from_center')) out.push(`${r.name} من ${m.from}`);
    if (m?.to && m.out === 'transferred') out.push(`${r.name} إلى ${m.to}`);
  }
  return out.length ? out.join(' · ') : null;
}

/** أسطر أسفل جدول الطلاب في Excel و PDF وسجل المتابعة: مفتاح الرموز، وتشكّل الحلقة، والمنتقلون (الفارغ لا يظهر) */
export function membershipFields(d: Pick<CircleExport, 'rows' | 'movement'>): HeaderField[] {
  const out: HeaderField[] = [];
  const legend = marksLegend(d);
  if (legend) out.push({ label: 'مفتاح الرموز', value: legend });
  const move = movementLine(d);
  if (move) out.push({ label: 'تشكّل الحلقة', value: move });
  const movers = moversLine(d);
  if (movers) out.push({ label: 'المنتقلون', value: movers });
  return out;
}
