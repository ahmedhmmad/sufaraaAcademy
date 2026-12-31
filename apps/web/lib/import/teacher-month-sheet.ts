// تقرير شهر المعلم بنموذج الأكاديمية كما يرسله (D225، spec/91 م-1): يُقرأ بلا قالب ولا ورقة meta.
// الترويسة بتسمياتها («اسم المحفظ/ـة : …»)، وأعمدة الجدول بنص رأسها لا برقمها، والخلايا المدموجة تُقرأ من خليتها الأولى.
// هنا القراءة والتفسير والمطابقة فقط، بلا كتابة؛ والحفظ في م-2.
import { normalizeArabic } from '@/lib/arabic';
import { SURAHS, pagesOfRange, quranIndex, type Surah } from '@/lib/quran';
import { surahFromName } from '@/lib/reports/notes-range';

export type Grid = string[][]; // grid[r][c]، والصفوف والأعمدة من 0؛ الخلية التابعة لدمج فارغة

export interface SheetHeader {
  teacher: string | null;
  phone: string | null;
  time: string | null;
  center: string | null;
  working_days: number | null;
  teacher_absence: number | null;
  /** «خطة شهر 12» في رأس العمود: الشهر التالي لشهر التقرير */
  plan_month: number | null;
}

export type ColKey = 'no' | 'name' | 'program' | 'from' | 'to' | 'pages' | 'review' | 'juz' | 'attendance' | 'plan' | 'notes';
export interface RawRow {
  /** رقم الصف في Excel (من 1) */
  row: number;
  cells: Record<ColKey, string>;
}
export interface ParsedSheet {
  header: SheetHeader;
  rows: RawRow[];
  missing: ColKey[];
}

export type Level = 'ok' | 'warn' | 'error';
export interface Issue {
  field: ColKey | 'student' | 'header';
  level: Exclude<Level, 'ok'>;
  message: string;
}
export type ProgramCode = 'hifz' | 'arabic_reading' | 'tathbeet' | 'tajweed_improvement';
export interface QuranEnd {
  surah: number;
  name: string;
  /** null حين كُتبت السورة بلا آية */
  ayah: number | null;
  /** «تمت» بعد اسم السورة */
  done: boolean;
}
export type Range = { kind: 'quran'; from: QuranEnd; to: QuranEnd; descending: boolean } | { kind: 'pages'; from: number; to: number };
export interface RowValue {
  row: number;
  name: string;
  status: string | null;
  program: ProgramCode | null;
  program_text: string;
  range: Range | null;
  pages: number | null;
  review: number | null;
  juz: number | null;
  attendance: number | null;
  plan: number | null;
  notes: string;
  issues: Issue[];
  /** نصوص الخلايا كما في الملف (لاقتراح القراءة، م-3) */
  cells: Record<ColKey, string>;
}

const COLS: ColKey[] = ['no', 'name', 'program', 'from', 'to', 'pages', 'review', 'juz', 'attendance', 'plan', 'notes'];
const AR = '٠١٢٣٤٥٦٧٨٩';
// علامات الاتجاه الخفية (من النسخ من Word أو واتساب) تُحذف قبل القراءة: «‏الانشقاق - 1‏» = «الانشقاق - 1»
const latin = (s: string) =>
  s.replace(/[‎‏‪-‮⁦-⁩؜﻿]/g, '').replace(/[٠-٩]/g, (d) => String(AR.indexOf(d))).replace(/[٫]/g, '.');
const n = (s: string) => normalizeArabic(s).replace(/ـ/g, '');

// ---------------------------------------------------------------- القراءة

/** الترويسة من «التسمية : القيمة» في الخلية نفسها، أو القيمة في أول خلية غير فارغة بعدها */
function headerValue(grid: Grid, upto: number, label: RegExp): string | null {
  for (let r = 0; r < upto; r++) {
    const row = grid[r] ?? [];
    for (let c = 0; c < row.length; c++) {
      const t = (row[c] ?? '').trim();
      if (!label.test(n(t))) continue;
      const after = t.includes(':') ? t.slice(t.indexOf(':') + 1).trim() : '';
      if (after) return after;
      const next = row.slice(c + 1).find((x) => x && x.trim());
      return next ? next.trim() : null;
    }
  }
  return null;
}

const intOf = (s: string | null): number | null => {
  const m = latin(s ?? '').match(/\d+/);
  return m ? Number(m[0]) : null;
};

export function parseGrid(grid: Grid): ParsedSheet | { error: string } {
  const headerRow = grid.findIndex((row) => row.some((c) => /اسم الطالب/.test(n(c ?? ''))));
  if (headerRow < 0) return { error: 'لم يُعثر على عمود «اسم الطالب»: هل هذا نموذج تقرير الشهر؟' };
  const col: Partial<Record<ColKey, number>> = {};
  let planMonth: number | null = null;
  const top = grid[headerRow] ?? [];
  const sub = grid[headerRow + 1] ?? [];
  const width = Math.max(top.length, sub.length);
  // العمود الذي تحت رأس مدموج (فارغ الرأس) يتبع الرأس قبله: «من السورة آية رقم» على عمودين (السورة | الآية)
  const owner: (ColKey | null)[] = [];
  let lastKey: ColKey | null = null;
  for (let c = 0; c < width; c++) {
    const t = n(top[c] ?? '');
    const s = n(sub[c] ?? '');
    // أو الرأس نفسه مكرراً في العمود التالي بلا دمج («من السورة آية رقم» في D وE)
    if ((!t && !s) || (c > 0 && s && s === n(sub[c - 1] ?? '') && (!t || t === n(top[c - 1] ?? '')))) {
      owner[c] = lastKey;
      continue;
    }
    const before = { ...col };
    owner[c] = null;
    if (t === 'م' && col.no === undefined) col.no = c;
    else if (/اسم الطالب/.test(t)) col.name = c;
    else if (/برنامج/.test(t)) col.program = c;
    else if (/^من /.test(s) || /^من السوره/.test(s)) col.from ??= c;
    else if (/^الي /.test(s) || /^الي السوره/.test(s)) col.to ??= c;
    else if (/عدد الصفحات/.test(s) && !/مراجعه/.test(t)) col.pages ??= c;
    else if (/مراجعه/.test(t)) col.review = c;
    else if (/الاجزاء|اجزاء/.test(t)) col.juz = c;
    else if (/الحضور/.test(t)) col.attendance = c;
    else if (/خطه/.test(t)) {
      col.plan = c;
      planMonth = intOf(t);
    } else if (/ملاحظات/.test(t)) col.notes = c;
    lastKey = (Object.keys(col) as ColKey[]).find((k) => col[k] === c && before[k] !== c) ?? null;
    owner[c] = lastKey;
  }
  const missing = (['name', 'from', 'to', 'pages', 'attendance'] as ColKey[]).filter((k) => col[k] === undefined);
  if (missing.includes('name')) return { error: 'عمود «اسم الطالب» غير موجود' };
  const firstData = headerRow + (col.from !== undefined && (grid[headerRow + 1] ?? []).some((x) => /^من/.test(n(x ?? ''))) ? 2 : 1);

  const header: SheetHeader = {
    teacher: headerValue(grid, headerRow, /اسم المحفظ/),
    phone: headerValue(grid, headerRow, /رقم الواتس|الجوال/),
    time: headerValue(grid, headerRow, /وقت التحفيظ/),
    center: headerValue(grid, headerRow, /اسم المركز/),
    working_days: intOf(headerValue(grid, headerRow, /ايام الدوام/)),
    teacher_absence: intOf(headerValue(grid, headerRow, /ايام الغياب/)),
    plan_month: planMonth,
  };
  const rows: RawRow[] = [];
  for (let r = firstData; r < grid.length; r++) {
    const row = grid[r] ?? [];
    // قيمة الحقل = خلايا أعمدته كلها بالترتيب («النمل» + «1» = «النمل 1»)
    const cellOf = (k: ColKey) =>
      col[k] === undefined
        ? ''
        : owner.map((o, c) => (c === col[k] || (c > col[k]! && o === k) ? (row[c] ?? '').trim() : '')).filter(Boolean).join(' ');
    const cells = Object.fromEntries(COLS.map((k) => [k, cellOf(k)])) as Record<ColKey, string>;
    if (!cells.name || cells.name.includes(':')) continue;
    rows.push({ row: r + 1, cells });
  }
  return { header, rows, missing: missing.filter((k) => k !== 'name') };
}

/** ورقة exceljs إلى شبكة نصوص: الخلية التابعة لدمج فارغة، والقيم المركّبة (نص منسَّق، معادلة، تاريخ) نصاً */
export function gridFromWorksheet(ws: {
  rowCount: number;
  columnCount: number;
  getRow(r: number): { getCell(c: number): { value: unknown; isMerged: boolean; master: { address: string }; address: string } };
}): Grid {
  const grid: Grid = [];
  for (let r = 1; r <= ws.rowCount; r++) {
    const out: string[] = [];
    for (let c = 1; c <= ws.columnCount; c++) {
      const cell = ws.getRow(r).getCell(c);
      out.push(cell.isMerged && cell.master.address !== cell.address ? '' : cellText(cell.value));
    }
    grid.push(out);
  }
  return grid;
}

function cellText(v: unknown): string {
  if (v == null) return '';
  if (v instanceof Date) return v.toISOString().slice(0, 10);
  if (typeof v === 'object') {
    const o = v as { richText?: { text: string }[]; text?: unknown; result?: unknown };
    if (o.richText) return o.richText.map((t) => t.text).join('').trim();
    if (o.text != null) return String(o.text).trim();
    if (o.result != null) return String(o.result).trim();
    return '';
  }
  return String(v).trim();
}

// ---------------------------------------------------------------- التفسير

/** مسافة التحرير (للإملاء المتقارب: «البقيرة» ← «البقرة») */
export function editDistance(a: string, b: string): number {
  const d = Array.from({ length: a.length + 1 }, (_, i) => [i, ...Array<number>(b.length).fill(0)]);
  for (let j = 1; j <= b.length; j++) d[0]![j] = j;
  for (let i = 1; i <= a.length; i++)
    for (let j = 1; j <= b.length; j++) d[i]![j] = Math.min(d[i - 1]![j]! + 1, d[i]![j - 1]! + 1, d[i - 1]![j - 1]! + (a[i - 1] === b[j - 1] ? 0 : 1));
  return d[a.length]![b.length]!;
}

const SURAH_KEYS = SURAHS.map((s) => [n(s.name).replace(/^ال/, ''), s] as const);

/** السورة من اسمها، ثم بالإملاء المتقارب (حرف واحد، أو حرفان لاسم طويل) إن كان أقربها وحيداً */
export function resolveSurah(name: string): { surah: Surah; fuzzy: boolean } | null {
  const exact = surahFromName(name);
  if (exact) return { surah: exact, fuzzy: false };
  const key = n(name).replace(/^سوره\s+/, '').replace(/^ال/, '');
  if (key.length < 3) return null;
  const max = key.length >= 6 ? 2 : 1;
  const scored = SURAH_KEYS.map(([k, s]) => ({ s, d: editDistance(key, k) })).filter((x) => x.d <= max).sort((a, b) => a.d - b.d);
  if (!scored.length || (scored[1] && scored[1].d === scored[0]!.d)) return null;
  return { surah: scored[0]!.s, fuzzy: true };
}

const DONE_RE = /\s*(تمت|تم|كامله|كاملة|كاملا|كاملاً)\s*$/;
const PAGE_RE = /^(?:ص|صفحه|صفحة|صقحه|صقحة|صحفه|صحفة)\s*\.?\s*(\d{1,3})$/;

type EndResult = { kind: 'quran'; end: QuranEnd; fuzzy: boolean } | { kind: 'page'; page: number; typo: boolean } | { kind: 'error'; message: string } | null;

export function parseEnd(text: string): EndResult {
  // شرطة زائدة في الطرفين («الحجر1-»، «-التوبة ٩٤») لا معنى لها
  const raw = latin(text).replace(/\s+/g, ' ').trim().replace(/^[-–ـ\s]+(?=\S)|(?<=\S)[-–ـ\s]+$/g, '');
  if (!raw || /^[-–*]+$/.test(raw)) return null;
  const pm = raw.replace(/\s+/g, ' ').match(PAGE_RE);
  if (pm) return { kind: 'page', page: Number(pm[1]), typo: /^ص[قح][حف]/.test(raw) && !/^صفح/.test(raw) };
  const done = DONE_RE.test(raw);
  let body = raw.replace(DONE_RE, '').replace(/\(\s*(\d{1,3})\s*\)/g, ' $1').trim();
  // الرقم قبل الاسم («1 الشعراء»، ويظهر في الخلية العربية «الشعراء 1»): يُقرأ كأنه بعده
  const lead = body.match(/^(\d{1,3})\s*[-–،,:]?\s*(\D.*)$/);
  if (lead) body = `${lead[2]!.trim()} ${lead[1]}`;
  const m = body.match(/^(.*?)\s*(\d{1,3})?$/);
  const name = (m?.[1] ?? '').replace(/[\s\-–،,:]*(?:الآية|آية|ايه|اية)?[\s\-–،,:]*$/, '').trim();
  const r = resolveSurah(name);
  if (!r) return { kind: 'error', message: `سورة غير معروفة: «${name || raw}»` };
  const ayah = m?.[2] ? Number(m[2]) : done ? r.surah.count : null;
  if (ayah !== null && (ayah < 1 || ayah > r.surah.count)) return { kind: 'error', message: `الآية ${ayah} خارج سورة ${r.surah.name} (آياتها ${r.surah.count})` };
  return { kind: 'quran', end: { surah: r.surah.number, name: r.surah.name, ayah, done }, fuzzy: r.fuzzy };
}

/** رقم المقدار: كسور مقبولة، و«-» صفر، والفارغ null */
export function parseAmount(text: string, max: number): { value: number | null; error?: string } {
  const t = latin(text).replace(/\s+/g, '').replace(/صفحات|صفحه|صفحة|ص|جزء|اجزاء|أجزاء|يوم|ايام|أيام/g, '');
  if (!t) return { value: null };
  if (/^[-–*]+$/.test(t)) return { value: 0 };
  if (!/^\d+(\.\d+)?$/.test(t)) return { value: null, error: `ليس رقماً: «${text}»` };
  const v = Number(t);
  if (v > max) return { value: v, error: `${v} أكبر من المسموح (${max})` };
  return { value: v };
}

export function programOf(text: string): { code: ProgramCode | null; composite: boolean } {
  const t = n(text);
  const found: ProgramCode[] = [];
  if (/تثبيت/.test(t)) found.push('tathbeet');
  if (/قراءه عربيه|القراءه العربيه|عربي/.test(t)) found.push('arabic_reading');
  if (/تحسين|تلاوه/.test(t)) found.push('tajweed_improvement');
  if (/حفظ|تحفيظ/.test(t) && !found.includes('tathbeet')) found.push('hifz');
  return { code: found.length === 1 ? found[0]! : null, composite: found.length > 1 };
}

const STATUS_RE = /\(\s*([^)]*?)\s*\)\s*$/;
const EVENT_RE = /انسحب|ترك|انقطع|توقف|غادر|نقل|بدا|بدأ|التحق|ختم/;

/** صفحات نطاق الحفظ في مصحف المدينة؛ التنازلي سورةً سورة (من «من» إلى آخر سورتها، ثم ما قبلها كاملة، حتى «إلى») */
export function quranRangePages(r: { from: QuranEnd; to: QuranEnd; descending: boolean }): number | null {
  if (r.from.ayah === null || r.to.ayah === null) return null;
  if (!r.descending) {
    const a = quranIndex(r.from.surah, r.from.ayah);
    const b = quranIndex(r.to.surah, r.to.ayah);
    return a !== null && b !== null && b >= a ? pagesOfRange(a, b) : null;
  }
  let total = 0;
  for (let s = r.from.surah; s >= r.to.surah; s--) {
    const sur = SURAHS[s - 1]!;
    const a = quranIndex(s, s === r.from.surah ? r.from.ayah : 1);
    const b = quranIndex(s, s === r.to.surah ? r.to.ayah : sur.count);
    if (a === null || b === null || b < a) return null;
    total += pagesOfRange(a, b);
  }
  return total;
}

export function interpretRow(raw: RawRow, workingDays: number | null): RowValue {
  const c = raw.cells;
  const issues: Issue[] = [];
  const sm = c.name.match(STATUS_RE);
  const name = c.name.replace(STATUS_RE, '').replace(/\s+/g, ' ').trim();
  const program = programOf(c.program);
  if (program.composite) issues.push({ field: 'program', level: 'error', message: `برنامج مركّب «${c.program}»: اختر برنامجاً واحداً` });
  else if (c.program && !program.code) issues.push({ field: 'program', level: 'error', message: `برنامج غير معروف «${c.program}»` });

  let range: Range | null = null;
  // رقمان مجردان («28» إلى «35») لا يكونان سورتين: صفحات كتاب (برنامج القراءة يُكتب هكذا)،
  // ومعهما كلمات الكتاب والاتجاه: «القاعدة من ص١» إلى «الى43» (القاعدة النورانية)
  const bare = (s: string) => {
    const t = latin(s).replace(/\s+/g, ' ').trim()
      .replace(/^(?:ال)?(?:قاعد[ةه]|نوراني[ةه]|كتاب)(?: ?ال(?:نوراني[ةه]|قاعد[ةه]))?\s*/, '')
      .replace(/^(?:من|الى|إلى|الي|حتى|لغاية)\s*/, '')
      .replace(/^(?:ص|صفحه|صفحة)\s*\.?\s*/, '');
    return /^\d{1,3}$/.test(t) ? Number(t) : null;
  };
  const pf = bare(c.from);
  const pt = bare(c.to);
  const bothBare = pf !== null && pt !== null && pf >= 1 && pt >= 1;
  const a: EndResult = bothBare ? { kind: 'page', page: pf, typo: false } : parseEnd(c.from);
  const b: EndResult = bothBare ? { kind: 'page', page: pt, typo: false } : parseEnd(c.to);
  for (const [k, e] of [['from', a], ['to', b]] as const) if (e?.kind === 'error') issues.push({ field: k, level: 'error', message: e.message });
  if (a?.kind === 'page' && b?.kind === 'page') {
    range = { kind: 'pages', from: a.page, to: b.page };
    if (a.typo || b.typo) issues.push({ field: 'from', level: 'warn', message: 'صُحّحت «صقحة» إلى «صفحة»' });
    if (b.page < a.page) issues.push({ field: 'to', level: 'error', message: `صفحة النهاية ${b.page} قبل البداية ${a.page}` });
  } else if (a?.kind === 'quran' && b?.kind === 'quran') {
    const from = a.end.ayah === null ? { ...a.end, ayah: a.end.done ? a.end.ayah : 1 } : a.end;
    // البداية بلا آية («المزمل»): من الآية 1 بلا تنبيه، فهكذا يكتبها المعلم
    // النهاية بلا آية («الناس»، «الشرح»): حتى آخر السورة، كما يقصده المعلم (ختم «علي الزهري» عند «الناس»)
    const to = b.end.ayah === null ? { ...b.end, ayah: SURAHS[b.end.surah - 1]!.count, done: true } : b.end;
    range = { kind: 'quran', from, to, descending: a.end.surah > b.end.surah };
    // داخل سورة واحدة لا يُعكس النطاق (الخادم يرفضه فيفشل حفظ الملف كله)
    if (!a.end.done && from.surah === to.surah && from.ayah !== null && to.ayah !== null && from.ayah > to.ayah) {
      issues.push({ field: 'to', level: 'error', message: `النطاق معكوس داخل «${to.name}»: من الآية ${from.ayah} إلى ${to.ayah}` });
    }
    if (a.end.done) issues.push({ field: 'from', level: 'warn', message: `«${a.end.name} تمت» في البداية: يبدأ الشهر بعد إتمامها` });
    if (b.end.ayah === null) issues.push({ field: 'to', level: 'warn', message: `«${b.end.name}» بلا آية في النهاية: حتى آخر السورة` });
    for (const [k, e] of [['from', a], ['to', b]] as const) if (e.fuzzy) issues.push({ field: k, level: 'warn', message: `صُحّحت «${k === 'from' ? c.from : c.to}» إلى «${e.end.name}»` });
  } else if (a && b && a.kind !== 'error' && b.kind !== 'error') {
    issues.push({ field: 'from', level: 'error', message: 'البداية والنهاية من نوعين مختلفين (سورة وصفحة)' });
  } else if (!!a !== !!b) {
    issues.push({ field: a ? 'to' : 'from', level: 'error', message: 'أحد طرفي النطاق فارغ' });
  }
  // البرنامج والنطاق متسقان: القراءة العربية بالصفحات، وغيرها بالسور
  if (range && program.code) {
    if (program.code === 'arabic_reading' && range.kind === 'quran') issues.push({ field: 'program', level: 'error', message: 'البرنامج «قراءة عربية» والنطاق سور' });
    if (program.code !== 'arabic_reading' && range.kind === 'pages') issues.push({ field: 'program', level: 'error', message: `البرنامج «${c.program}» والنطاق صفحات كتاب` });
  }

  const amt = (k: ColKey, max: number) => {
    const r = parseAmount(c[k], max);
    if (r.error) issues.push({ field: k, level: 'error', message: r.error });
    return r.value;
  };
  // كلمة بلا رقم في عمود الصفحات («اختبرت»، «انتقل»): حال الطالب لا عدد؛ تُضاف إلى الملاحظات ولا تمنع الصف
  const pagesWord = c.pages && !/[\d٠-٩]/.test(c.pages) && /[\u0600-\u06FF]{2,}/.test(c.pages) ? c.pages.trim() : null;
  if (pagesWord) issues.push({ field: 'pages', level: 'warn', message: `«${pagesWord}» في عمود الصفحات: تُكتب في الملاحظات` });
  const pages = pagesWord ? null : amt('pages', 604);
  const review = amt('review', 604);
  // الأجزاء المحفوظة معلومة جانبية لا تُسقط حفظ الشهر (spec/135): الكسر يُكتب منه المكتمل والأصل في الملاحظات، وغير المقروء لا يُكتب
  const jr = parseAmount(c.juz, 30);
  const juz = jr.error || jr.value === null ? null : Math.floor(jr.value);
  const juzNote = juz !== null && juz !== jr.value ? `الأجزاء المحفوظة في الملف: ${jr.value}` : null;
  if (jr.error) issues.push({ field: 'juz', level: 'warn', message: `الأجزاء المحفوظة لا تُكتب: ${jr.error}` });
  if (juzNote) issues.push({ field: 'juz', level: 'warn', message: `الأجزاء المحفوظة ${jr.value}: يُكتب المكتمل منها (${juz})، والأصل في الملاحظات` });
  const attendance = amt('attendance', 31);
  const plan = amt('plan', 604);
  if (attendance !== null && !Number.isInteger(attendance)) issues.push({ field: 'attendance', level: 'error', message: `أيام الحضور عدد صحيح (${attendance})` });
  if (attendance !== null && workingDays !== null && attendance > workingDays) issues.push({ field: 'attendance', level: 'warn', message: `الحضور ${attendance} أكثر من أيام الدوام ${workingDays}` });
  if (range && pages === null && !pagesWord) issues.push({ field: 'pages', level: 'warn', message: 'عدد الصفحات فارغ' });
  // اتساق الصف: الصفحات المكتوبة والمسافة بين «من» و«إلى» في مصحف المدينة (فرق كبير = خطأ في أحدهما على الأرجح)
  const est = range?.kind === 'quran' ? quranRangePages(range) : null;
  if (est !== null && pages !== null && pages > 0 && Math.abs(est - pages) > Math.max(2, pages * 0.5)) {
    issues.push({ field: 'pages', level: 'warn', message: `عدد الصفحات ${pages} لا يوافق النطاق (نحو ${Math.round(est * 2) / 2} صفحة)` });
  }
  const said = pagesWord ? [pagesWord, c.notes].filter(Boolean).join('؛ ') : c.notes;
  if (said && EVENT_RE.test(said)) issues.push({ field: 'notes', level: 'warn', message: `ملاحظة فيها حدث: «${said}» (لا يتغير التسجيل آلياً)` });
  const notes = [said, juzNote].filter(Boolean).join('؛ ');

  return {
    row: raw.row, name, status: sm ? sm[1]!.trim() || null : null, program: program.code, program_text: c.program, range,
    pages, review, juz, attendance, plan, notes, issues, cells: c,
  };
}

// ---------------------------------------------------------------- المطابقة

export interface RosterStudent {
  id: string;
  name: string;
  /** له رصد يومي في الشهر (حفظ أو مراجعة أو قراءة أو حضور) */
  has_month_records: boolean;
}
export type Match =
  | { kind: 'exact'; student: RosterStudent }
  | { kind: 'close'; student: RosterStudent; reason: string }
  | { kind: 'none'; suggestions: RosterStudent[] };

const tokens = (s: string) => n(s).split(' ').filter(Boolean);

/** كلمات الاسم الأقصر كلها في الأطول بترتيبها، والأول نفسه («عبد الله الزق» في «عبد الله محمد الزق») */
function subsequence(short: string[], long: string[]): boolean {
  if (!short.length || short[0] !== long[0]) return false;
  let i = 0;
  for (const t of long) if (t === short[i]) i++;
  return i === short.length;
}

/** الاسم الأول، و«عبد» مع ما بعده («عبد الرحمن» = «عبدالرحمن») */
function firstName(s: string): string {
  const t = tokens(s);
  return t[0] === 'عبد' && t[1] ? t[0] + t[1] : t[0] ?? '';
}

export function matchStudent(name: string, roster: RosterStudent[]): Match {
  const key = tokens(name).join(' ');
  const exact = roster.filter((s) => tokens(s.name).join(' ') === key);
  if (exact.length === 1) return { kind: 'exact', student: exact[0]! };
  if (exact.length > 1) return { kind: 'none', suggestions: exact };
  const t = tokens(name);
  const sub = roster.filter((s) => {
    const u = tokens(s.name);
    return t.length >= 2 && (subsequence(t, u) || subsequence(u, t));
  });
  if (sub.length === 1) return { kind: 'close', student: sub[0]!, reason: 'اسم أقصر أو أطول' };
  const scored = roster
    .map((s) => {
      const k = tokens(s.name).join(' ');
      return { s, r: 1 - editDistance(key, k) / Math.max(key.length, k.length, 1) };
    })
    .sort((x, y) => y.r - x.r);
  const best = scored[0];
  // الإملاء المتقارب لا يربط آلياً إلا والاسم الأول نفسه (بفارق حرف): «محمود هيثم جرادة» ليس «أحمد هيثم جرادة» (أخوان)
  if (best && best.r >= 0.85 && !(scored[1] && scored[1].r === best.r) && sub.length === 0 && editDistance(firstName(name), firstName(best.s.name)) <= 1) return { kind: 'close', student: best.s, reason: 'إملاء متقارب' };
  return { kind: 'none', suggestions: (sub.length ? sub : scored.filter((x) => x.r >= 0.5).map((x) => x.s)).slice(0, 3) };
}

/** اسمان للشخص أو المركز نفسه بعد التوحيد: أحدهما يحوي الآخر، أو كلماته بترتيبها (و«مركز» في أوله لا تُحسب) */
export function namesMatch(a: string, b: string): boolean {
  const x = n(a).replace(/^مركز /, '');
  const y = n(b).replace(/^مركز /, '');
  if (!x || !y) return false;
  return x.includes(y) || y.includes(x) || subsequence(tokens(x), tokens(y)) || subsequence(tokens(y), tokens(x));
}

export interface SheetCircle {
  id: string;
  name: string;
  center: string;
  teachers: string[];
}

/** حلقة الملف من ترويسته (م-4): معلم يطابق «اسم المحفظ» ومركز يطابق «اسم المركز»؛ وحيدة أو لا شيء */
export function matchCircle(header: Pick<SheetHeader, 'teacher' | 'center'>, circles: SheetCircle[]): { circle: SheetCircle | null; candidates: SheetCircle[] } {
  // ثم الاسم الأول والأخير وحدهما (خطأ كتابة في الوسط: «أنس طع سعيد الحتو»)، إن لم يطابق شيء غيرهما
  const firstLast = (s: string) => { const t = tokens(s); return t.length >= 2 ? `${t[0]} ${t[t.length - 1]}` : null; };
  let byTeacher = header.teacher ? circles.filter((c) => c.teachers.some((t) => namesMatch(t, header.teacher!))) : [];
  if (!byTeacher.length && header.teacher && firstLast(header.teacher)) byTeacher = circles.filter((c) => c.teachers.some((t) => firstLast(t) === firstLast(header.teacher!)));
  const both = header.center ? byTeacher.filter((c) => namesMatch(c.center, header.center!)) : byTeacher;
  const candidates = both.length ? both : byTeacher;
  return { circle: candidates.length === 1 ? candidates[0]! : null, candidates };
}

export interface PreviewRow extends RowValue {
  match: Match;
  level: Level;
}

export interface Preview {
  header: SheetHeader;
  headerIssues: Issue[];
  rows: PreviewRow[];
  counts: Record<Level, number>;
}

export function buildPreview(
  sheet: ParsedSheet,
  ctx: { roster: RosterStudent[]; teacher: string | null; center: string | null; month: number },
): Preview {
  const headerIssues: Issue[] = [];
  const same = (a: string | null, b: string | null) => !a || !b || namesMatch(a, b);
  if (!same(sheet.header.teacher, ctx.teacher)) headerIssues.push({ field: 'header', level: 'warn', message: `المحفظ في الملف «${sheet.header.teacher}» ومعلم الحلقة «${ctx.teacher}»` });
  if (!same(sheet.header.center, ctx.center)) headerIssues.push({ field: 'header', level: 'warn', message: `المركز في الملف «${sheet.header.center}» والحلقة في «${ctx.center}»` });
  if (sheet.header.plan_month !== null && sheet.header.plan_month !== (ctx.month % 12) + 1) {
    headerIssues.push({ field: 'header', level: 'warn', message: `الملف فيه «خطة شهر ${sheet.header.plan_month}»، والشهر المختار ${ctx.month}` });
  }
  for (const k of sheet.missing) headerIssues.push({ field: 'header', level: 'warn', message: `عمود غير موجود في الملف: ${COL_AR[k]}` });

  const rows: PreviewRow[] = sheet.rows.map((raw) => {
    const v = interpretRow(raw, sheet.header.working_days);
    const match = matchStudent(v.name, ctx.roster);
    const issues = [...v.issues];
    if (match.kind === 'none') issues.push({ field: 'student', level: 'error', message: 'لم يُعثر على الطالب في الحلقة: يُربط أو يُنشأ من قائمة المراجعة' });
    if (match.kind === 'close') issues.push({ field: 'student', level: 'warn', message: `مطابقة تقريبية (${match.reason}) بـ«${match.student.name}»` });
    if (match.kind !== 'none' && match.student.has_month_records) {
      issues.push({ field: 'student', level: 'error', message: 'له رصد يومي في هذا الشهر: يُختار بين الرصد والملف' });
    }
    return { ...v, issues, match, level: 'ok' as Level };
  });
  // طالب واحد لصفين في الملف
  const seen = new Map<string, PreviewRow[]>();
  for (const r of rows) if (r.match.kind !== 'none') seen.set(r.match.student.id, [...(seen.get(r.match.student.id) ?? []), r]);
  for (const list of seen.values()) if (list.length > 1) for (const r of list) r.issues.push({ field: 'student', level: 'error', message: `طالب واحد لأكثر من صف (الصفوف ${list.map((x) => x.row).join('، ')})` });
  for (const r of rows) r.level = r.issues.some((i) => i.level === 'error') ? 'error' : r.issues.length ? 'warn' : 'ok';
  const counts = { ok: 0, warn: 0, error: 0 } as Record<Level, number>;
  for (const r of rows) counts[r.level]++;
  return { header: sheet.header, headerIssues, rows, counts };
}

export const COL_AR: Record<ColKey, string> = {
  no: 'م', name: 'اسم الطالب', program: 'البرنامج', from: 'من', to: 'إلى', pages: 'عدد الصفحات', review: 'صفحات المراجعة',
  juz: 'الأجزاء المحفوظة', attendance: 'أيام الحضور', plan: 'خطة الشهر التالي', notes: 'ملاحظات',
};

/** عرض طرف النطاق: «البقرة 5»، و«الأنبياء (تمت)» */
export function formatQuranEnd(e: QuranEnd): string {
  return e.done ? `${e.name} (تمت)` : e.ayah === null ? e.name : `${e.name} ${e.ayah}`;
}

/** يقرأ ملف .xlsx في المتصفح (أول ورقة فيها «اسم الطالب») */
export async function parseTeacherSheetFile(file: File): Promise<ParsedSheet | { error: string }> {
  if (file.size > 5 * 1024 * 1024) return { error: 'الملف أكبر من 5 ميغابايت' };
  const ExcelJS = (await import('exceljs')).default;
  const wb = new ExcelJS.Workbook();
  try {
    await wb.xlsx.load(await file.arrayBuffer());
  } catch {
    return { error: 'تعذّرت قراءة الملف: تأكد أنه ملف Excel (.xlsx) سليم' };
  }
  let last: { error: string } = { error: 'لا ورقة في الملف' };
  for (const ws of wb.worksheets) {
    const r = parseGrid(gridFromWorksheet(ws as unknown as Parameters<typeof gridFromWorksheet>[0]));
    if (!('error' in r)) return r;
    last = r;
  }
  return last;
}

/** خلايا يُقترح لها بالذكاء الاصطناعي (م-3): طرف نطاق لم يُفهم، أو برنامج غير معروف (لا المركّب: اختياره للرافع) */
// ويُرسل معها سياق صفها بلا اسم الطالب (البرنامج و«من» و«إلى» والصفحات) وسبب الإرسال، فيستنتج من الخلايا المجاورة
// ما يحتاج تأكيداً لا ما فشل فقط («إلى» بلا آية، تصحيح إملاء، صفحات لا توافق النطاق). الاقتراح لا يُطبَّق قبل قبوله.
export interface AiCellInput {
  id: string;
  column: 'range' | 'program';
  text: string;
  reason?: string;
  context?: { program: string; from: string; to: string; pages: string };
}

export function aiCellsOf(rows: RowValue[]): AiCellInput[] {
  const out: AiCellInput[] = [];
  const cut = (s: string) => s.slice(0, 80);
  for (const r of rows) {
    const context = { program: cut(r.cells.program), from: cut(r.cells.from), to: cut(r.cells.to), pages: cut(r.cells.pages) };
    const pagesIssue = r.issues.find((i) => i.field === 'pages' && /لا يوافق/.test(i.message));
    for (const k of ['from', 'to'] as const) {
      const t = r.cells[k];
      if (!t) continue;
      const issue = r.issues.find((i) => i.field === k) ?? pagesIssue;
      if (issue) out.push({ id: `${r.row}:${k}`, column: 'range', text: cut(t), reason: issue.message.slice(0, 160), context });
    }
    if (r.cells.program && !programOf(r.cells.program).code && !programOf(r.cells.program).composite) {
      out.push({ id: `${r.row}:program`, column: 'program', text: cut(r.cells.program), reason: 'برنامج غير معروف', context });
    }
  }
  return out.slice(0, 50);
}

export interface EndSuggestion {
  /** «الصف:to» كمفاتيح applyCellFixes */
  id: string;
  value: string;
  from: string;
  why: string;
}

/**
 * اقتراح نهاية النطاق حين يكون خطؤها محسوماً من الصف نفسه (spec/135 ب-3)، ولا يُطبَّق قبل قبوله:
 * رقم بلا سورة («61») ← سورة البداية؛ وآية بعد آخر السورة («المطففين 41») ← آخرها.
 */
export function endSuggestions(rows: RowValue[]): EndSuggestion[] {
  const out: EndSuggestion[] = [];
  for (const r of rows) {
    const text = r.cells.to;
    if (parseEnd(text)?.kind !== 'error') continue;
    const add = (value: string, why: string) => out.push({ id: `${r.row}:to`, value, from: text, why });
    const t = latin(text).trim();
    const from = parseEnd(r.cells.from);
    if (/^\d{1,3}$/.test(t)) {
      if (from?.kind !== 'quran' || from.end.done) continue;
      const ayah = Number(t);
      if (ayah >= (from.end.ayah ?? 1) && ayah <= SURAHS[from.end.surah - 1]!.count) add(`${from.end.name} ${ayah}`, 'رقم بلا سورة: السورة من خانة «من»');
      continue;
    }
    const named = parseEnd(t.replace(/\d+/g, ' '));
    const ayah = Number(t.match(/\d+/)?.[0] ?? 0);
    if (named?.kind !== 'quran') continue;
    const count = SURAHS[named.end.surah - 1]!.count;
    if (ayah > count) add(`${named.end.name} ${count}`, `آيات ${named.end.name} ${count}: حتى آخر السورة`);
  }
  return out;
}

/** الملف بعد قبول اقتراحات: نص الخلية يُستبدل («الصف:العمود» ← القيمة؛ البرنامج رمزه يُكتب باسمه) */
export function applyCellFixes(sheet: ParsedSheet, fixes: Record<string, string>): ParsedSheet {
  const NAME: Record<string, string> = { hifz: 'حفظ', arabic_reading: 'قراءة عربية', tathbeet: 'تثبيت', tajweed_improvement: 'تحسين تلاوة' };
  if (!Object.keys(fixes).length) return sheet;
  return {
    ...sheet,
    rows: sheet.rows.map((r) => {
      const cells = { ...r.cells };
      for (const k of ['from', 'to', 'program'] as const) {
        const v = fixes[`${r.row}:${k}`];
        if (v) cells[k] = k === 'program' ? NAME[v] ?? v : v;
      }
      return { ...r, cells };
    }),
  };
}

// ---------------------------------------------------------------- صف الحفظ (م-2)

export type Measure = 'quran' | 'book' | 'pages';
export interface ImportRow {
  row: number;
  student_id: string;
  /** الاسم في الملف: يُزيله من قائمة «لم يُحفظوا» لرفع سابق (D303) */
  name?: string;
  mode?: 'file_total';
  program?: string;
  new?: { start_idx: number; end_idx: number; quarters: number };
  review_quarters?: number;
  reading?: { from: number; to: number };
  tathbeet?: { start_idx: number | null; end_idx: number | null; quarters: number };
  direction?: 'asc' | 'desc';
  memorized_juz?: number;
  attendance?: number;
  plan_quarters?: number;
  notes?: string;
}

/** صف من الملف لن يُحفظ: يُعرض قبل الحفظ ويبقى في التقرير الشهري حتى يُستكمل (D303، spec/135 ب-4) */
export interface UnsavedRow {
  row: number;
  name: string;
  student_id?: string;
  reason: string;
}

/** من اختير له «أبقِ الرصد اليومي» بياناته في النظام، فليس ساقطاً */
export function unsavedRows(rows: { row: number; name: string; student_id: string | null; state: 'ok' | 'warn' | 'error' | 'skip'; kept: boolean; errors: string[] }[]): UnsavedRow[] {
  return rows
    .filter((r) => r.state === 'error' || (r.state === 'skip' && !r.kept))
    .map((r) => ({
      row: r.row,
      name: r.name,
      // الطالب الجديد أو غير المسجل بعد («new:»، «ex:») يُذكر باسمه في الملف
      ...(r.student_id && !r.student_id.includes(':') ? { student_id: r.student_id } : {}),
      reason: r.state === 'skip' ? 'تخطّاه من رفع الملف' : r.errors.join('؛ ') || 'لم يُحسم',
    }));
}

/** نطاق السور إلى فهرسي الآيات. «السورة تمت» في البداية: يبدأ الشهر بأول السورة التالية في اتجاه الحفظ */
export function quranIdxRange(r: Extract<Range, { kind: 'quran' }>): { start: number; end: number } | null {
  let fs = r.from.surah;
  let fa = r.from.ayah ?? 1;
  if (r.from.done) {
    fs = r.descending ? fs - 1 : fs + 1;
    fa = 1;
  }
  const start = quranIndex(fs, fa);
  const end = r.to.ayah === null ? null : quranIndex(r.to.surah, r.to.ayah);
  return start === null || end === null ? null : { start, end };
}

const FIX_FIELDS: ColKey[] = ['from', 'to', 'pages', 'review', 'juz', 'attendance', 'plan'];
const q4 = (pages: number) => Math.round(pages * 4 * 1000) / 1000;

/**
 * ما يُرسل للخادم لصف واحد بحسب طريقة قياس البرنامج: التحفيظ (بالسور) حفظ جديد ومراجعة واتجاه، والكتاب قراءة من صفحة إلى صفحة،
 * والتثبيت صفحات (ونطاقه إن كُتب). blockers: ما يمنع الحفظ حتى يُصحَّح الملف؛ dropped: ما لا يُكتب لهذا البرنامج.
 */
export function toImportRow(
  v: RowValue,
  o: { student_id: string; measure: Measure; program?: string; mode?: 'file_total' },
): { row: ImportRow | null; blockers: string[]; dropped: string[] } {
  const blockers = v.issues.filter((i) => i.level === 'error' && FIX_FIELDS.includes(i.field as ColKey)).map((i) => i.message);
  const dropped: string[] = [];
  const out: ImportRow = { row: v.row, student_id: o.student_id };
  if (o.mode) out.mode = o.mode;
  if (o.program) out.program = o.program;
  const pages = v.pages ?? 0;
  const range = v.range;
  if (o.measure === 'quran') {
    if (range?.kind === 'pages') blockers.push('النطاق صفحات كتاب والبرنامج بالسور: اختر برنامج الكتاب أو صحّح النطاق');
    else if (range?.kind === 'quran' && pages > 0) {
      const idx = quranIdxRange(range);
      if (!idx) blockers.push('تعذّر تحديد آيتي البداية والنهاية');
      else out.new = { start_idx: idx.start, end_idx: idx.end, quarters: q4(pages) };
      // الاتجاه لا يُعرف من نطاق داخل سورة واحدة
      if (range.from.surah !== range.to.surah) out.direction = range.descending ? 'desc' : 'asc';
    } else if (range?.kind === 'quran' && v.pages === null) blockers.push('عدد الصفحات فارغ');
    else if (!range && pages > 0) blockers.push('صفحات الحفظ بلا نطاق «من» و«إلى»');
    if ((v.review ?? 0) > 0) out.review_quarters = q4(v.review!);
    if (v.juz !== null) out.memorized_juz = v.juz;
  } else if (o.measure === 'book') {
    if (range?.kind === 'quran') blockers.push('النطاق سور والبرنامج بكتاب: اختر برنامجاً بالسور أو صحّح النطاق');
    else if (range?.kind === 'pages') out.reading = { from: range.from, to: range.to };
    if ((v.review ?? 0) > 0) dropped.push('المراجعة');
  } else {
    if (range && v.pages === null) blockers.push('عدد الصفحات فارغ');
    else if (pages > 0) {
      const idx = range?.kind === 'quran' ? quranIdxRange(range) : null;
      if (range?.kind === 'pages') blockers.push('التثبيت بالسور لا بصفحات الكتاب');
      else out.tathbeet = { start_idx: idx?.start ?? null, end_idx: idx?.end ?? null, quarters: q4(pages) };
    }
    if ((v.review ?? 0) > 0) dropped.push('المراجعة');
    if (v.juz !== null) out.memorized_juz = v.juz;
  }
  if (v.attendance !== null) out.attendance = v.attendance;
  if (v.plan !== null) out.plan_quarters = Math.round(v.plan * 4);
  if (v.notes) out.notes = v.notes.slice(0, 1000);
  return { row: blockers.length ? null : out, blockers, dropped };
}
