// التقرير الإداري الأسبوعي والشهري والسنوي (spec/127، spec/128): منطق القيم والمجاميع والفترات وتقسيم صفحات PDF.
// بلا اتصال: صالح للخادم والعميل.

export type Kind = 'hifz' | 'course';
export type PeriodType = 'week' | 'month' | 'year';
export type Scope = Kind | 'both';

const ATTENDANCE = ['circles', 'students', 'recorded', 'present', 'marks', 'reports_approved', 'reports_draft'] as const;
const EXTRA = ['sard_events', 'sard_students', 'other_events'] as const;
/** أنواع الدورات في نموذج «حصر إنجازات المراكز»؛ «أخرى» إضافة حتى لا تسقط دورة. والتحديد في القاعدة (course_report_type) */
export const COURSE_TYPES = [
  { key: 'reading', label: 'القراءة\nالعربية', done: 'الخريجون' },
  { key: 'qualifying', label: 'الأحكام\nالتأهيلية', done: 'الخريجون' },
  { key: 'advanced', label: 'الأحكام\nالعليا', done: 'الخريجون' },
  { key: 'tafsir', label: 'التفسير', done: 'الخريجون' },
  { key: 'sanad_prep', label: 'تأهيل\nالسند', done: 'الخريجون' },
  { key: 'sanad', label: 'السند', done: 'أتموا' },
  { key: 'other', label: 'دورات\nأخرى', done: 'الخريجون' },
] as const;
type CourseType = (typeof COURSE_TYPES)[number]['key'];
export type Metric = (typeof ATTENDANCE)[number] | (typeof EXTRA)[number] | `c_${CourseType}` | `g_${CourseType}`;
const TYPE_METRICS = COURSE_TYPES.flatMap((t) => [`c_${t.key}`, `g_${t.key}`] as Metric[]);
/** مقاييس الأسبوعي */
export const METRICS: readonly Metric[] = ATTENDANCE;
const ALL_METRICS: readonly Metric[] = [...ATTENDANCE, ...EXTRA, ...TYPE_METRICS];
/** null: لا مصدر لها في الموقع ولم تُكتب بعد */
export type Values = Record<Metric, number | null>;
export type WorkStatus = 'done' | 'ongoing' | 'postponed';

export interface WorkRow { title: string; details: string; status: WorkStatus }
export interface StepRow { title: string; owner: string; due: string }
export interface Fact {
  center_id: string; center: string; kind: Kind; metric: Metric;
  site: number | null; edited: number | null; site_at_edit: number | null; note: string | null; by: string | null; at: string | null;
}
export interface SourceWork extends WorkRow { period_type: PeriodType; scope: Scope; start: string; end: string }
export interface WeeklyReport {
  /** week_start وweek_end بداية الفترة ونهايتها أياً كانت الدورية */
  id: string; period_type: PeriodType; scope: Scope; week_start: string; week_end: string; summary: string | null; notes: string | null;
  works: WorkRow[]; next_steps: StepRow[]; previous_steps: StepRow[]; hidden: string[]; facts: Fact[]; facts_at: string;
  /** أعمال التقارير الأقصر داخل الفترة، للنقل منها */
  source_works: SourceWork[];
  /** أول تسجيل حضور في الموقع (في السنوي) */
  records_from: string | null;
  status: 'draft' | 'approved'; version: number; approved_at: string | null; approved_by: string | null; reopen_reason: string | null; can_approve: boolean;
  /** آخر طباعة من مدير القسم (spec/129)، وهل تغيّر التقرير بعدها */
  printed_at: string | null; printed_by: string | null; printed_stale: boolean;
  /** حذف المسودة والبدء من جديد (D293)، وعدد الأرقام المعدّلة التي ستُمحى */
  can_delete: boolean; edits: number;
}

export const STATUS_AR: Record<WorkStatus, string> = { done: 'منجز', ongoing: 'مستمر', postponed: 'مؤجل' };
/** ما طبعه مدير القسم خرج من يده، فهو بانتظار الاعتماد لا مسودة (spec/129) */
export const statusLabel = (r: Pick<WeeklyReport, 'status' | 'printed_at'>) => (r.status === 'approved' ? 'معتمد' : r.printed_at ? 'بانتظار الاعتماد' : 'مسودة');
/** تنبيه حذف المسودة: ما سيُمحى فعلاً (D293) */
export function draftLoss(r: { works: number; edits: number }): string {
  const parts = [r.works ? `الأعمال المكتوبة (${r.works})` : '', r.edits ? `الأرقام المعدّلة يدوياً (${r.edits})` : ''].filter(Boolean);
  return `${parts.length ? `سيُحذف نهائياً كل ما كُتب في المسودة، ومنه ${parts.join(' و')}` : 'سيُحذف نهائياً كل ما كُتب في المسودة'}، ولا يمكن التراجع.`;
}
export const KIND_TITLE: Record<Kind, string> = { hifz: 'حلقات التحفيظ', course: 'الدورات' };
export const SCOPE_AR: Record<Scope, string> = { both: 'التحفيظ والدورات', hifz: 'حلقات التحفيظ', course: 'الدورات' };
export const PERIOD_AR: Record<PeriodType, { adj: string; noun: string }> = {
  week: { adj: 'الأسبوعي', noun: 'الأسبوع' }, month: { adj: 'الشهري', noun: 'الشهر' }, year: { adj: 'السنوي', noun: 'السنة' },
};

/** عنوان الحقل على سطرين للجدول، بحسب النوع والدورية */
export function metricLabel(m: Metric, kind: Kind, period: PeriodType = 'week'): string {
  const c = kind === 'course';
  const type = COURSE_TYPES.find((t) => m === `c_${t.key}` || m === `g_${t.key}`);
  if (type) return `${type.label.replace('\n', ' ')}\n${m.startsWith('c_') ? 'العدد' : type.done}`;
  const active = period === 'week';
  // صياغة المالك لنموذج الدورات (D292)
  if (m === 'students' && c && !active) return `عدد الطلاب الملتحقين\nبالدورات خلال ${period === 'year' ? 'العام' : 'الشهر'}`;
  const of = period === 'year' ? 'التقارير الشهرية' : 'تقارير الشهر';
  return ({
    circles: active ? (c ? 'الدورات\nالنشطة' : 'الحلقات\nالنشطة') : c ? 'عدد\nالدورات' : 'عدد\nالحلقات',
    students: active ? 'الطلاب\nالمنضمون' : 'الطلاب\nالملتحقون', recorded: c ? 'دورات\nسجّلت' : 'حلقات\nسجّلت',
    present: 'الحضور', marks: 'المسجَّل', reports_approved: `${of}\nالمعتمدة`, reports_draft: `${of}\nالمسودة`,
    sard_events: 'فعاليات\nالسرد القرآني', sard_students: 'طلاب سردوا\nأجزاء من القرآن', other_events: 'فعاليات\nأخرى',
  } as Record<Metric, string>)[m];
}

const iso = (d: Date) => d.toISOString().slice(0, 10);
const at = (s: string) => new Date(`${s}T00:00:00Z`);

/** سبت الأسبوع الذي يقع فيه اليوم (الأسبوع من السبت إلى الجمعة) */
export function weekStartOf(day: string): string {
  const d = at(day);
  d.setUTCDate(d.getUTCDate() - ((d.getUTCDay() + 1) % 7));
  return iso(d);
}
/** الأسابيع الأخيرة، الأحدث أولاً */
export function recentWeeks(today: string, n: number): string[] {
  const first = at(weekStartOf(today));
  return Array.from({ length: n }, (_, i) => iso(new Date(first.getTime() - i * 7 * 86400000)));
}

const DAY = new Intl.DateTimeFormat('ar-u-nu-latn', { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' });
export const longDay = (s: string) => DAY.format(at(s));
/** يوم اللحظة بتوقيت القاهرة */
export const cairoDay = (t: string) => new Intl.DateTimeFormat('en-CA', { timeZone: 'Africa/Cairo' }).format(new Date(t));
/** وقت جلب الأرقام بتوقيت القاهرة */
export const factsTime = (t: string) => new Date(t).toLocaleString('ar-u-nu-latn', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'Africa/Cairo' });
export const weekLabel = (start: string, end: string) => `من السبت ${longDay(start)} إلى الجمعة ${longDay(end)}`;
const MONTH = new Intl.DateTimeFormat('ar-u-nu-latn', { month: 'long', year: 'numeric', timeZone: 'UTC' });
export const monthLabel = (s: string) => MONTH.format(at(s));
export const periodLabel = (type: PeriodType, start: string, end: string) =>
  type === 'week' ? weekLabel(start, end) : type === 'month' ? `شهر ${monthLabel(start)}` : `سنة ${start.slice(0, 4)}`;
export function periodEnd(type: PeriodType, start: string): string {
  const d = at(start);
  if (type === 'week') d.setUTCDate(d.getUTCDate() + 6);
  else if (type === 'month') d.setUTCMonth(d.getUTCMonth() + 1, 0);
  else d.setUTCFullYear(d.getUTCFullYear(), 11, 31);
  return iso(d);
}
/** الفترات الأخيرة، الأحدث (الجارية) أولاً */
export function recentPeriods(type: PeriodType, today: string, n: number): string[] {
  if (type === 'week') return recentWeeks(today, n);
  const [y, m] = [Number(today.slice(0, 4)), Number(today.slice(5, 7)) - 1];
  return Array.from({ length: n }, (_, i) => iso(new Date(type === 'month' ? Date.UTC(y, m - i, 1) : Date.UTC(y - i, 0, 1))));
}
type Period = Pick<WeeklyReport, 'period_type' | 'scope'>;
export const reportTitle = (r: Period) => `التقرير الإداري ${PERIOD_AR[r.period_type].adj}${r.scope === 'both' ? '' : `: ${SCOPE_AR[r.scope]}`}`;

/** عنوان الورقة: ما لم يُعتمد يُكتب حاله بجانبه */
export const paperTitle = (r: Period & Pick<WeeklyReport, 'status' | 'printed_at'>) => `${reportTitle(r)}${r.status === 'draft' ? ` (${statusLabel(r)})` : ''}`;

export const finalValue = (f: Pick<Fact, 'site' | 'edited'>) => f.edited ?? f.site;
/** تغيّرت قيمة الموقع بعد أن عُدّلت القيمة */
export const siteMoved = (f: Pick<Fact, 'site' | 'edited' | 'site_at_edit'>) => f.edited !== null && f.site_at_edit !== null && f.site !== f.site_at_edit;

export interface CenterRow { center_id: string; center: string; hidden: boolean; cells: Partial<Record<Metric, Fact>>; values: Values }
/** جدول معروض: أعمدته أرقام تُعدَّل، ثم أعمدة تُحسب منها ولا تُكتب */
export interface View {
  key: 'attendance' | 'extra' | 'types'; title: string; metrics: readonly Metric[];
  computed: { label: string; get: (v: Values) => string }[]; hideKey: string; hidden: boolean;
}
export interface KindTable { kind: Kind; period: PeriodType; hidden: boolean; rows: CenterRow[]; total: Values; views: View[] }

export const showValue = (n: number | null) => (n === null ? '—' : String(n));
/** المجموع بلا الفارغ؛ وإن كانت كلها فارغة فهو فارغ لا صفر */
const add = (list: (number | null)[]) => (list.every((n) => n === null) ? null : list.reduce<number>((a, n) => a + (n ?? 0), 0));
/** عدد الدورات في الشهري والسنوي مجموع أنواعها، فلا يختلفان */
const derive = (v: Values): Values => {
  const types = add(COURSE_TYPES.map((t) => v[`c_${t.key}`] ?? null));
  return types === null ? v : { ...v, circles: types };
};
const RATE = { label: 'نسبة\nالحضور', get: (v: Values) => attendanceRate(v) };

function viewsOf(kind: Kind, period: PeriodType, hidden: string[]): View[] {
  const during = `في الموقع خلال ${PERIOD_AR[period].noun}`;
  const view = (x: Omit<View, 'hidden'>): View => ({ ...x, hidden: hidden.includes(kind) || hidden.includes(x.hideKey) });
  if (period === 'week' || kind === 'hifz') {
    const main = view({ key: 'attendance', title: `${KIND_TITLE[kind]} ${during}`, metrics: ATTENDANCE, computed: [RATE], hideKey: kind });
    return period === 'week' ? [main] : [main, view({ key: 'extra', title: 'السرد القرآني والفعاليات', metrics: EXTRA, computed: [], hideKey: 'hifz-extra' })];
  }
  return [
    view({
      key: 'types', title: `الدورات وخريجوها خلال ${PERIOD_AR[period].noun}`, metrics: ['students', ...TYPE_METRICS, 'other_events'], hideKey: 'course',
      computed: [{ label: 'مجموع\nالدورات', get: (v) => showValue(v.circles) }, { label: 'مجموع\nالخريجين', get: (v) => showValue(add(COURSE_TYPES.map((t) => v[`g_${t.key}`]))) }],
    }),
    view({ key: 'attendance', title: `حضور الدورات وتقاريرها ${during}`, metrics: ATTENDANCE.filter((m) => m !== 'circles' && m !== 'students'), computed: [RATE], hideKey: 'course-attendance' }),
  ];
}

const rowKey = (kind: Kind, center: string) => `${kind}:${center}`;
export const toggleHidden = (hidden: string[], key: string) => (hidden.includes(key) ? hidden.filter((h) => h !== key) : [...hidden, key]);

/** جدول لكل نوع (لا يُخلطان، D284). المجموع من القيم النهائية للصفوف الظاهرة وحدها */
export function kindTables(r: Pick<WeeklyReport, 'facts' | 'hidden' | 'period_type'>): KindTable[] {
  return (['hifz', 'course'] as const).flatMap((kind) => {
    const byCenter = new Map<string, CenterRow>();
    for (const f of r.facts) {
      if (f.kind !== kind) continue;
      const row = byCenter.get(f.center_id) ?? { center_id: f.center_id, center: f.center, hidden: r.hidden.includes(rowKey(kind, f.center_id)), cells: {}, values: Object.fromEntries(ALL_METRICS.map((m) => [m, null])) as Values };
      row.cells[f.metric] = f;
      row.values[f.metric] = finalValue(f);
      byCenter.set(f.center_id, row);
    }
    const rows = [...byCenter.values()].map((x) => ({ ...x, values: derive(x.values) }));
    if (!rows.length) return [];
    const shown = rows.filter((x) => !x.hidden);
    const total = Object.fromEntries(ALL_METRICS.map((m) => [m, shown.length ? add(shown.map((x) => x.values[m])) : 0])) as Values;
    return [{ kind, period: r.period_type, hidden: r.hidden.includes(kind), rows, total, views: viewsOf(kind, r.period_type, r.hidden) }];
  });
}

/** نسبة الحضور تُحسب ولا تُكتب؛ وبلا تسجيل ليست 0% */
export function attendanceRate(v: Pick<Values, 'present' | 'marks'>): string {
  if (!v.marks || v.marks <= 0) return 'لا يوجد تسجيل';
  const present = v.present ?? 0;
  // 100% لمن حضر كله فقط: 999 من 1000 تُقرَّب إلى 99
  const pct = Math.round((present / v.marks) * 100);
  return `${present < v.marks ? Math.min(pct, 99) : pct}%`;
}

/** خطأ في صف قبل إرساله (والقاعدة تتحقق أيضاً). optional: ما لا مصدر له في الموقع فيجوز تركه فارغاً */
export function rowProblem(input: Values, kind: Kind, metrics: readonly Metric[] = METRICS, optional: readonly Metric[] = []): string | null {
  const v = derive(input);
  const bad = (m: Metric) => { const n = v[m]; return n === null ? !optional.includes(m) : !Number.isInteger(n) || n < 0 || n > 999999; };
  if (metrics.some(bad)) return 'اكتب أعداداً صحيحة غير سالبة في كل الخانات';
  if ((v.present ?? 0) > (v.marks ?? 0)) return 'الحضور لا يزيد على المسجَّل';
  if ((v.recorded ?? 0) > (v.circles ?? 0)) return kind === 'course' ? 'الدورات التي سجّلت لا تزيد على عدد الدورات' : 'الحلقات التي سجّلت لا تزيد على عدد الحلقات';
  return null;
}

/** بنود المتابعة السابقة التي لم تُنقل بعد إلى أعمال هذا الأسبوع */
export const pendingSteps = (previous: StepRow[], works: Pick<WorkRow, 'title'>[]) => previous.filter((p) => !works.some((w) => w.title.trim() === p.title.trim()));

const sameWork = (a: Pick<WorkRow, 'title' | 'details'>, b: Pick<WorkRow, 'title' | 'details'>) => a.title.trim() === b.title.trim() && a.details.trim() === b.details.trim();
/** أعمال التقارير السابقة التي لم تُنقل بعد، بلا تكرار */
export const pendingWorks = (source: SourceWork[], works: WorkRow[]) =>
  source.filter((s, i) => !works.some((w) => sameWork(w, s)) && source.findIndex((x) => sameWork(x, s)) === i);

export const reportFileBase = (r: Period & Pick<WeeklyReport, 'week_start'>) =>
  `${reportTitle(r).replace(':', '')} ${r.period_type === 'week' ? r.week_start : r.week_start.slice(0, r.period_type === 'month' ? 7 : 4)}`;

// ---------------------------------------------------------------- صفحات PDF
export type Block =
  | { type: 'heading'; text: string; h: number }
  | { type: 'text'; text: string; h: number }
  | { type: 'note'; text: string; h: number }
  | { type: 'works'; rows: { n: number; row: WorkRow }[]; h: number }
  | { type: 'steps'; rows: { n: number; row: StepRow }[]; h: number }
  | { type: 'facts'; table: KindTable; view: View; rows: CenterRow[]; total: Values | null; h: number }
  | { type: 'sign'; h: number };

/** المنطقة الآمنة 196mm؛ يُترك هامش لاختلاف قياس الخط بين المتصفحات (وتحتها 14mm قبل التذييل) */
export const PAGE_MM = 191;
const TITLE_MM = 18;
/** الصفحة العرضية لجدول أنواع الدورات: منطقتها الآمنة 132mm (LANDSCAPE_SAFE) */
export const LAND_MM = 127;
const TYPES_HEAD_MM = 21;
// مقيسة من الصفحة المرسومة (Chrome، خط Tajawal) بزيادة يسيرة: سطر الفقرة 14px، وسطر الجدول 13px
const TEXT_LINE = 6;
const CELL_LINE = 5.5;
const CELL_PAD = 3.8;
const HEAD_MM = 11.7;
const NOTE_MM = 6.3;
const SIGN_MM = 13;
const TABLE_HEAD_MM = 10;
const FACT_HEAD_MM = 12.6;
const FACT_ROW_MM = 8.15;
const lines = (s: string, perLine: number) => Math.max(1, Math.ceil(s.length / perLine));

/** فقرة أطول من نصف صفحة تُقسم عند مسافة حتى لا تتجاوز صفحتها */
function chunks(p: string, max = 900): string[] {
  const out: string[] = [];
  let rest = p;
  while (rest.length > max) {
    const cut = rest.lastIndexOf(' ', max);
    const k = cut > max / 2 ? cut : max;
    out.push(rest.slice(0, k).trim());
    rest = rest.slice(k).trim();
  }
  return rest ? [...out, rest] : out;
}

const workH = ({ row }: { row: WorkRow }) => Math.max(lines(row.title, 24), lines(row.details, 56)) * CELL_LINE + CELL_PAD;
const stepH = ({ row }: { row: StepRow }) => Math.max(lines(row.title, 44), lines(row.owner, 20), lines(row.due, 16)) * CELL_LINE + CELL_PAD;

/** جدول أنواع الدورات 19 عموداً: صفحته عرضية */
export const isLandscape = (blocks: Block[]) => blocks.some((b) => b.type === 'facts' && b.view.key === 'types');
const factHead = (v: View) => (v.key === 'types' ? TYPES_HEAD_MM : FACT_HEAD_MM);

/** يفصل آخر صف من جدول إلى جدول مستقل برأسه (والمجموع معه)، أو null لجدول من صف واحد */
function splitLast(b: Block): [Block, Block] | null {
  if (b.type === 'works' && b.rows.length > 1) {
    const h = workH(b.rows.at(-1)!);
    return [{ ...b, rows: b.rows.slice(0, -1), h: b.h - h }, { ...b, rows: b.rows.slice(-1), h: TABLE_HEAD_MM + h }];
  }
  if (b.type === 'steps' && b.rows.length > 1) {
    const h = stepH(b.rows.at(-1)!);
    return [{ ...b, rows: b.rows.slice(0, -1), h: b.h - h }, { ...b, rows: b.rows.slice(-1), h: TABLE_HEAD_MM + h }];
  }
  if (b.type === 'facts' && b.rows.length > 1) {
    const h = FACT_ROW_MM * (b.total ? 2 : 1);
    return [{ ...b, rows: b.rows.slice(0, -1), total: null, h: b.h - h }, { ...b, rows: b.rows.slice(-1), h: factHead(b.view) + h }];
  }
  return null;
}

/** لا تبقى الورقة الأخيرة بسطور المصدر والتوقيع وحدها: يُنقل إليها آخر محتوى الصفحة السابقة */
function fillLastPage(pages: Block[][]): Block[][] {
  const last = pages.at(-1)!;
  const prev = pages.at(-2);
  if (!prev || last.some((b) => b.type !== 'note' && b.type !== 'sign')) return pages;
  const keep = [...prev];
  const moved: Block[] = [];
  while (keep.at(-1)?.type === 'note') moved.unshift(keep.pop()!);
  const b = keep.pop();
  if (!b) return pages;
  const parts = splitLast(b);
  if (parts) {
    keep.push(parts[0]);
    moved.unshift(parts[1]);
  } else {
    moved.unshift(b);
    if (keep.at(-1)?.type === 'heading') moved.unshift(keep.pop()!);
  }
  const next = [...moved, ...last];
  if (!keep.length || next.reduce((n, x) => n + x.h, 0) > (isLandscape(next) ? LAND_MM : PAGE_MM)) return pages;
  return [...pages.slice(0, -2), keep, next];
}

/** سطور ما تحت الجداول: المصدر، وحدود الأرقام، ومعنى العلامات */
function factNotes(r: WeeklyReport, views: { t: KindTable; view: View }[]): string[] {
  const cells = views.flatMap(({ t, view }) => t.rows.filter((x) => !x.hidden).flatMap((x) => view.metrics.map((m) => ({ m, v: x.values[m], f: x.cells[m] }))));
  const fetched = r.facts_at.slice(0, 10);
  const manual = cells.filter((c) => c.f?.site === null);
  const types = views.some((x) => x.view.key === 'types');
  return [
    `المصدر: موقع الأكاديمية، ${longDay(fetched)}.${r.period_type === 'year' ? '' : ` تقارير الشهر: شهر ${Number(r.week_end.slice(5, 7))}.`}`,
    ...(r.period_type !== 'week' && r.week_end > fetched ? [`الأرقام حتى ${longDay(fetched)}، و${PERIOD_AR[r.period_type].noun} لم ${r.period_type === 'year' ? 'تنتهِ' : 'ينتهِ'} بعد.`] : []),
    ...(r.records_from && r.records_from > r.week_start ? [`سجلات الحضور في الموقع تبدأ من ${monthLabel(r.records_from)}.`] : []),
    ...(types ? ['الخريج: ناجح في اختبار نهائي معتمد. ودورات أخرى: إتقان الفاتحة، والأحكام التمهيدية، وتلقين جزء عمّ، وغيرها.'] : []),
    ...(cells.some((c) => c.m === 'marks' && c.v === 0) ? ['عدم التسجيل في الموقع لا يعني توقف الحلقة أو الدورة.'] : []),
    ...(manual.some((c) => c.v !== null) ? ['أرقام السرد القرآني من إفادة المراكز.'] : []),
    ...(manual.some((c) => c.v === null) ? ['«—» لم ترد قيمته.'] : []),
    ...(cells.some((c) => c.f && c.f.site !== null && c.f.edited !== null) ? ['* قيمة عدّلتها الإدارة.'] : []),
  ];
}

/** يقسم التقرير إلى صفحات: العنوان لا ينفصل عن أول سطر بعده، ورأس الجدول يتكرر */
export function reportPages(r: WeeklyReport): Block[][] {
  const pages: Block[][] = [[]];
  let left = PAGE_MM - TITLE_MM;
  let land = false;
  const fresh = (wide = false) => { pages.push([]); land = wide; left = wide ? LAND_MM : PAGE_MM; };
  const put = (b: Block) => { pages.at(-1)!.push(b); left -= b.h; };
  // على الصفحة العرضية لا يأتي بعد الجدول إلا سطور المصدر والتوقيع
  const need = (h: number, tail = false) => { if (land && !tail) fresh(); else if (h > left && pages.at(-1)!.length) fresh(); };

  const paragraphs = (title: string, text: string | null) => {
    const parts = (text ?? '').split('\n').flatMap((p) => chunks(p.trim())).filter(Boolean);
    parts.forEach((p, i) => {
      const h = lines(p, 92) * TEXT_LINE + 1.5;
      need(h + (i ? 0 : HEAD_MM));
      if (!i) put({ type: 'heading', text: title, h: HEAD_MM });
      put({ type: 'text', text: p, h });
    });
  };
  function table<T>(title: string, rows: T[], headH: number, rowH: (x: T) => number, make: (rows: T[], h: number, last: boolean) => Block, tail = 0, wide = false) {
    if (!rows.length) return;
    if (wide) {
      if (pages.at(-1)!.length) fresh(true);
      else { land = true; left = LAND_MM - (pages.length === 1 ? TITLE_MM : 0); }
    } else need(HEAD_MM + headH + rowH(rows[0]!) + (rows.length === 1 ? tail : 0));
    put({ type: 'heading', text: title, h: HEAD_MM });
    let cur: T[] = [];
    let h = headH;
    rows.forEach((x, i) => {
      const rh = rowH(x) + (i === rows.length - 1 ? tail : 0);
      if (cur.length && h + rh > left) {
        put(make(cur, h, false));
        fresh(wide);
        cur = [];
        h = headH;
      }
      cur.push(x);
      h += rh;
    });
    put(make(cur, h, true));
  }

  paragraphs('الملخص', r.summary);
  table('الأعمال', r.works.map((row, i) => ({ n: i + 1, row })), TABLE_HEAD_MM, workH, (rows, h) => ({ type: 'works', rows, h }));
  const views = kindTables(r).flatMap((t) => t.views.filter((v) => !v.hidden && t.rows.some((x) => !x.hidden)).map((view) => ({ t, view })));
  views.forEach(({ t, view }) => {
    table(view.title, t.rows.filter((x) => !x.hidden), factHead(view), () => FACT_ROW_MM,
      (rows, h, last) => ({ type: 'facts', table: t, view, rows, total: last ? t.total : null, h }), FACT_ROW_MM, view.key === 'types');
  });
  if (views.length) {
    const notes = factNotes(r, views);
    need(notes.length * NOTE_MM, true);
    notes.forEach((text) => put({ type: 'note', text, h: NOTE_MM }));
  }
  table('المتابعة في الفترة القادمة', r.next_steps.map((row, i) => ({ n: i + 1, row })), TABLE_HEAD_MM, stepH, (rows, h) => ({ type: 'steps', rows, h }));
  paragraphs('ملاحظات واحتياجات', r.notes);
  need(SIGN_MM, true);
  put({ type: 'sign', h: SIGN_MM });
  return fillLastPage(pages);
}
