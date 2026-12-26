// التقرير الإداري الأسبوعي (spec/127): منطق القيم والمجاميع والأسابيع وتقسيم صفحات PDF. بلا اتصال: صالح للخادم والعميل.

export type Kind = 'hifz' | 'course';
export const METRICS = ['circles', 'students', 'recorded', 'present', 'marks', 'reports_approved', 'reports_draft'] as const;
export type Metric = (typeof METRICS)[number];
export type WorkStatus = 'done' | 'ongoing' | 'postponed';

export interface WorkRow { title: string; details: string; status: WorkStatus }
export interface StepRow { title: string; owner: string; due: string }
export interface Fact {
  center_id: string; center: string; kind: Kind; metric: Metric;
  site: number; edited: number | null; site_at_edit: number | null; note: string | null; by: string | null; at: string | null;
}
export interface WeeklyReport {
  id: string; week_start: string; week_end: string; summary: string | null; notes: string | null;
  works: WorkRow[]; next_steps: StepRow[]; previous_steps: StepRow[]; hidden: string[]; facts: Fact[]; facts_at: string;
  status: 'draft' | 'approved'; version: number; approved_at: string | null; approved_by: string | null; reopen_reason: string | null; can_approve: boolean;
}

export const STATUS_AR: Record<WorkStatus, string> = { done: 'منجز', ongoing: 'مستمر', postponed: 'مؤجل' };
export const KIND_TITLE: Record<Kind, string> = { hifz: 'حلقات التحفيظ', course: 'الدورات' };
/** عنوان الحقل على سطرين للجدول، بحسب النوع */
export const metricLabel = (m: Metric, kind: Kind): string => {
  const c = kind === 'course';
  return {
    circles: c ? 'الدورات\nالنشطة' : 'الحلقات\nالنشطة', students: 'الطلاب\nالمنضمون', recorded: c ? 'دورات\nسجّلت' : 'حلقات\nسجّلت',
    present: 'الحضور', marks: 'المسجَّل', reports_approved: 'تقارير الشهر\nالمعتمدة', reports_draft: 'تقارير الشهر\nالمسودة',
  }[m];
};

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
export const weekLabel = (start: string, end: string) => `من السبت ${longDay(start)} إلى الجمعة ${longDay(end)}`;

export const finalValue = (f: Pick<Fact, 'site' | 'edited'>) => f.edited ?? f.site;
/** تغيّرت قيمة الموقع بعد أن عُدّلت القيمة */
export const siteMoved = (f: Pick<Fact, 'site' | 'edited' | 'site_at_edit'>) => f.edited !== null && f.site_at_edit !== null && f.site !== f.site_at_edit;

export interface CenterRow { center_id: string; center: string; hidden: boolean; cells: Record<Metric, Fact>; values: Record<Metric, number> }
export interface KindTable { kind: Kind; hidden: boolean; rows: CenterRow[]; total: Record<Metric, number> }

const rowKey = (kind: Kind, center: string) => `${kind}:${center}`;
export const toggleHidden = (hidden: string[], key: string) => (hidden.includes(key) ? hidden.filter((h) => h !== key) : [...hidden, key]);

/** جدول لكل نوع (لا يُخلطان، D284). المجموع من القيم النهائية للصفوف الظاهرة وحدها */
export function kindTables(r: Pick<WeeklyReport, 'facts' | 'hidden'>): KindTable[] {
  return (['hifz', 'course'] as const).flatMap((kind) => {
    const byCenter = new Map<string, CenterRow>();
    for (const f of r.facts) {
      if (f.kind !== kind) continue;
      const row = byCenter.get(f.center_id) ?? { center_id: f.center_id, center: f.center, hidden: r.hidden.includes(rowKey(kind, f.center_id)), cells: {} as CenterRow['cells'], values: {} as CenterRow['values'] };
      row.cells[f.metric] = f;
      row.values[f.metric] = finalValue(f);
      byCenter.set(f.center_id, row);
    }
    const rows = [...byCenter.values()];
    if (!rows.length) return [];
    const total = Object.fromEntries(METRICS.map((m) => [m, rows.reduce((n, x) => n + (x.hidden ? 0 : x.values[m]), 0)])) as Record<Metric, number>;
    return [{ kind, hidden: r.hidden.includes(kind), rows, total }];
  });
}

/** نسبة الحضور تُحسب ولا تُكتب؛ وبلا تسجيل ليست 0% */
export function attendanceRate(v: Pick<Record<Metric, number>, 'present' | 'marks'>): string {
  if (v.marks <= 0) return 'لا يوجد تسجيل';
  // 100% لمن حضر كله فقط: 999 من 1000 تُقرَّب إلى 99
  const pct = Math.round((v.present / v.marks) * 100);
  return `${v.present < v.marks ? Math.min(pct, 99) : pct}%`;
}

/** خطأ في صف قبل إرساله (والقاعدة تتحقق أيضاً) */
export function rowProblem(v: Record<Metric, number>, kind: Kind): string | null {
  if (METRICS.some((m) => !Number.isInteger(v[m]) || v[m] < 0 || v[m] > 999999)) return 'اكتب أعداداً صحيحة غير سالبة في كل الخانات';
  if (v.present > v.marks) return 'الحضور لا يزيد على المسجَّل';
  if (v.recorded > v.circles) return kind === 'course' ? 'الدورات التي سجّلت لا تزيد على الدورات النشطة' : 'الحلقات التي سجّلت لا تزيد على الحلقات النشطة';
  return null;
}

/** بنود المتابعة السابقة التي لم تُنقل بعد إلى أعمال هذا الأسبوع */
export const pendingSteps = (previous: StepRow[], works: Pick<WorkRow, 'title'>[]) => previous.filter((p) => !works.some((w) => w.title.trim() === p.title.trim()));

export const reportFileBase = (start: string) => `التقرير الإداري الأسبوعي ${start}`;

// ---------------------------------------------------------------- صفحات PDF
export type Block =
  | { type: 'heading'; text: string; h: number }
  | { type: 'text'; text: string; h: number }
  | { type: 'note'; text: string; h: number }
  | { type: 'works'; rows: { n: number; row: WorkRow }[]; h: number }
  | { type: 'steps'; rows: { n: number; row: StepRow }[]; h: number }
  | { type: 'facts'; kind: Kind; rows: CenterRow[]; total: Record<Metric, number> | null; h: number }
  | { type: 'sign'; h: number };

/** المنطقة الآمنة 196mm؛ يُترك هامش لاختلاف قياس الخط بين المتصفحات (وتحتها 14mm قبل التذييل) */
export const PAGE_MM = 191;
const TITLE_MM = 18;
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
    return [{ ...b, rows: b.rows.slice(0, -1), total: null, h: b.h - h }, { ...b, rows: b.rows.slice(-1), h: FACT_HEAD_MM + h }];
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
  if (!keep.length || next.reduce((n, x) => n + x.h, 0) > PAGE_MM) return pages;
  return [...pages.slice(0, -2), keep, next];
}

/** يقسم التقرير إلى صفحات: العنوان لا ينفصل عن أول سطر بعده، ورأس الجدول يتكرر */
export function reportPages(r: WeeklyReport): Block[][] {
  const pages: Block[][] = [[]];
  let left = PAGE_MM - TITLE_MM;
  const fresh = () => { pages.push([]); left = PAGE_MM; };
  const put = (b: Block) => { pages.at(-1)!.push(b); left -= b.h; };
  const need = (h: number) => { if (h > left && pages.at(-1)!.length) fresh(); };

  const paragraphs = (title: string, text: string | null) => {
    const parts = (text ?? '').split('\n').flatMap((p) => chunks(p.trim())).filter(Boolean);
    parts.forEach((p, i) => {
      const h = lines(p, 92) * TEXT_LINE + 1.5;
      need(h + (i ? 0 : HEAD_MM));
      if (!i) put({ type: 'heading', text: title, h: HEAD_MM });
      put({ type: 'text', text: p, h });
    });
  };
  function table<T>(title: string, rows: T[], headH: number, rowH: (x: T) => number, make: (rows: T[], h: number, last: boolean) => Block, tail = 0) {
    if (!rows.length) return;
    need(HEAD_MM + headH + rowH(rows[0]!) + (rows.length === 1 ? tail : 0));
    put({ type: 'heading', text: title, h: HEAD_MM });
    let cur: T[] = [];
    let h = headH;
    rows.forEach((x, i) => {
      const rh = rowH(x) + (i === rows.length - 1 ? tail : 0);
      if (cur.length && h + rh > left) {
        put(make(cur, h, false));
        fresh();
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
  const tables = kindTables(r).filter((t) => !t.hidden && t.rows.some((x) => !x.hidden));
  tables.forEach((t) => {
    table(`${KIND_TITLE[t.kind]} في الموقع خلال الأسبوع`, t.rows.filter((x) => !x.hidden), FACT_HEAD_MM, () => FACT_ROW_MM,
      (rows, h, last) => ({ type: 'facts', kind: t.kind, rows, total: last ? t.total : null, h }), FACT_ROW_MM);
  });
  if (tables.length) {
    const shown = tables.flatMap((t) => t.rows.filter((x) => !x.hidden));
    const notes = [
      `المصدر: موقع الأكاديمية، ${longDay(r.facts_at.slice(0, 10))}. تقارير الشهر: شهر ${Number(r.week_end.slice(5, 7))}.`,
      ...(shown.some((x) => x.values.marks === 0) ? ['عدم التسجيل في الموقع لا يعني توقف الحلقة أو الدورة.'] : []),
      ...(shown.some((x) => METRICS.some((m) => x.cells[m].edited !== null)) ? ['* قيمة عدّلتها الإدارة.'] : []),
    ];
    need(notes.length * NOTE_MM);
    notes.forEach((text) => put({ type: 'note', text, h: NOTE_MM }));
  }
  table('المتابعة في الفترة القادمة', r.next_steps.map((row, i) => ({ n: i + 1, row })), TABLE_HEAD_MM, stepH, (rows, h) => ({ type: 'steps', rows, h }));
  paragraphs('ملاحظات واحتياجات', r.notes);
  need(SIGN_MM);
  put({ type: 'sign', h: SIGN_MM });
  return fillLastPage(pages);
}
