// استيراد بيانات الطلاب من ملف نموذج «بيانات الطلاب» (D182، spec/75): دوال نقية قابلة للاختبار.
// الأعمدة تُكتشف بعناوينها لا بمواضعها، والقيم تُطبَّع وتُتحقق صفاً صفاً، والمكرر داخل الملف يُدمج بحسم معلَن.
// لا شيء هنا يكتب في القاعدة: المطابقة والإضافة والتحديث في الدالة students_form_run (معاملة واحدة).
import { latinDigits } from '@/lib/identity';
import { normalizePhone } from '@/lib/phone';

// ---------------------------------------------------------------- تطبيع النص
const INVISIBLE = /[‎‏‪-‮⁦-⁩​﻿]/g;
/** نص الخلية بلا علامات اتجاه خفية ولا مسافات زائدة */
export function cleanText(v: unknown): string {
  return String(v ?? '').replace(INVISIBLE, '').replace(/\s+/g, ' ').trim();
}
/** تطبيع الاسم للمقارنة داخل الملف: يطابق private.norm_ar_name في القاعدة (أ إ آ ← ا، ة ← ه، ى ← ي، بلا تطويل) */
export function normName(v: string): string {
  return cleanText(v).replace(/ـ/g, '').replace(/[أإآ]/g, 'ا').replace(/ة/g, 'ه').replace(/ى/g, 'ي');
}
const normHeader = (v: string) =>
  normName(v).replace(/[ً-ٰٟ]/g, '').replace(/[\s:：()（）/\\.\-_*؟?]/g, '').toLowerCase();

// ---------------------------------------------------------------- الأعمدة
export type FieldKey = 'submitted_at' | 'center' | 'name' | 'birth' | 'national_id' | 'whatsapp' | 'gender' | 'program' | 'delivery' | 'juz' | 'plan' | 'courses' | 'joined' | 'teacher';

interface ColumnSpec {
  key: FieldKey;
  label: string;
  required: boolean;
  /** أجزاء من العنوان المطبَّع تدل عليه (الأولى المطابقة تكفي) */
  match: string[];
}
export const FORM_COLUMNS: ColumnSpec[] = [
  { key: 'submitted_at', label: 'طابع زمني', required: false, match: ['طابعزمني', 'timestamp'] },
  { key: 'center', label: 'المركز', required: true, match: ['المركز'] },
  { key: 'name', label: 'اسم الطالب', required: true, match: ['اسمالطالب'] },
  { key: 'birth', label: 'تاريخ الميلاد', required: true, match: ['تاريخالميلاد'] },
  { key: 'national_id', label: 'رقم هوية الطالب', required: false, match: ['رقمهويه', 'رقمالهويه'] },
  { key: 'whatsapp', label: 'رقم الواتساب', required: false, match: ['الواتساب', 'واتساب'] },
  { key: 'gender', label: 'الجنس', required: false, match: ['الجنس'] },
  { key: 'program', label: 'برنامج الطالب', required: false, match: ['برنامجالطالب'] },
  { key: 'delivery', label: 'نظام التسميع', required: false, match: ['نظامالتسميع'] },
  { key: 'juz', label: 'عدد الأجزاء المحفوظة', required: false, match: ['عددالاجزاءالتي', 'عددالاجزاء'] },
  { key: 'plan', label: 'خطة الطالب الشهرية', required: false, match: ['خطهالطالب'] },
  { key: 'courses', label: 'الدورات الحاصل عليها', required: false, match: ['الدوراتالحاصل'] },
  { key: 'joined', label: 'تاريخ الالتحاق بالحلقة', required: false, match: ['تاريخالتحاق'] },
  { key: 'teacher', label: 'اسم المحفظ', required: false, match: ['اسمالمحفظ'] },
];

export type ColumnMap = Partial<Record<FieldKey, number>>;

/** يكتشف أعمدة الملف من صف العناوين. يعيد الخريطة والمفقود المطلوب، أو خطأً إن كان الملف من نوع آخر. */
export function detectColumns(headers: string[]): { map: ColumnMap; missing: string[]; unknown: string[] } {
  const map: ColumnMap = {};
  const used = new Set<number>();
  const hs = headers.map(normHeader);
  // الأخص أولاً حتى لا يلتقط «المركز» عمودَ «اسم المحفظ» مثلاً: نمرّ بالمواصفات الأطول مطابقةً أولاً
  const order = [...FORM_COLUMNS].sort((a, b) => Math.max(...b.match.map((m) => m.length)) - Math.max(...a.match.map((m) => m.length)));
  for (const spec of order) {
    const idx = hs.findIndex((h, i) => !used.has(i) && h !== '' && spec.match.some((m) => h.includes(m)));
    if (idx >= 0) {
      map[spec.key] = idx;
      used.add(idx);
    }
  }
  const missing = FORM_COLUMNS.filter((c) => c.required && map[c.key] === undefined).map((c) => c.label);
  const unknown = headers.filter((h, i) => cleanText(h) !== '' && !used.has(i)).map(cleanText);
  return { map, missing, unknown };
}

// ---------------------------------------------------------------- القيم
export function parseGender(v: string): 'm' | 'f' | null | 'bad' {
  const t = normName(v);
  if (!t) return null;
  if (['ذكر', 'm', 'male'].includes(t)) return 'm';
  if (['انثي', 'انثى', 'f', 'female'].includes(normName('أنثى')) && ['انثي', 'f', 'female'].includes(t)) return 'f';
  return 'bad';
}

/** تاريخ ISO من Date أو نص. الصيغة الغامضة (يوم/شهر أقل من 13) أو السنة الخارجة عن المعقول ← null مع سبب. */
export function parseDate(v: unknown, today = new Date()): { value: string | null; error?: string } {
  if (v == null || v === '') return { value: null };
  let y: number, m: number, d: number;
  if (v instanceof Date) {
    if (Number.isNaN(v.getTime())) return { value: null, error: 'تاريخ غير صالح' };
    y = v.getUTCFullYear();
    m = v.getUTCMonth() + 1;
    d = v.getUTCDate();
  } else {
    const t = latinDigits(cleanText(v));
    if (!t) return { value: null };
    let mm = /^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})/.exec(t);
    if (mm) {
      y = +mm[1]!; m = +mm[2]!; d = +mm[3]!;
    } else if ((mm = /^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})$/.exec(t))) {
      const a = +mm[1]!, b = +mm[2]!;
      y = +mm[3]!;
      if (a > 12) { d = a; m = b; } else if (b > 12) { m = a; d = b; } else return { value: null, error: `تاريخ غامض (${t}): اكتبه بصيغة 2020-01-31` };
    } else return { value: null, error: `تاريخ غير مفهوم (${t})` };
  }
  const iso = `${String(y).padStart(4, '0')}-${String(m).padStart(2, '0')}-${String(d).padStart(2, '0')}`;
  const dt = new Date(`${iso}T00:00:00Z`);
  if (y < 1900 || Number.isNaN(dt.getTime()) || dt.getUTCMonth() + 1 !== m || dt.getUTCDate() !== d) return { value: null, error: `تاريخ غير صالح (${iso})` };
  if (dt.getTime() > Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), today.getUTCDate())) return { value: null, error: `تاريخ في المستقبل (${iso})` };
  return { value: iso };
}

/**
 * رقم الهوية: أرقام فقط، 9 خانات (فلسطين) أو 14 (مصر). يُحفظ نصاً فيبقى الصفر الأول للنصوص.
 * الخلية الرقمية تفقد الصفر الأول في Excel نفسه: فرقم 8 خانات يُرفض بتلميح لا يُحشى بصفر تخميناً.
 */
export function parseNationalId(v: unknown): { value: string | null; error?: string } {
  if (v == null || v === '') return { value: null };
  const raw = typeof v === 'number' ? (Number.isSafeInteger(v) ? String(v) : v.toLocaleString('fullwide', { useGrouping: false })) : cleanText(v);
  const t = latinDigits(raw).replace(/[\s\-_.]/g, '');
  if (!t) return { value: null };
  if (!/^\d+$/.test(t)) return { value: null, error: `رقم الهوية «${cleanText(v)}» ليس رقماً` };
  if (t.length === 9 || t.length === 14) return { value: t };
  const hint = t.length === 8 ? ' (ربما سقط صفر أول: اكتبه نصاً)' : '';
  return { value: null, error: `رقم الهوية ${t.length} خانة والمقبول 9 أو 14${hint}` };
}

export function parsePhone(v: unknown): { value: string | null; error?: string } {
  if (v == null || v === '') return { value: null };
  let t = latinDigits(cleanText(typeof v === 'number' ? String(v) : v)).replace(/^[±]/, '');
  if (!t) return { value: null };
  if (/^1[0125]\d{8}$/.test(t)) t = `0${t}`; // جوال مصري سقط صفره الأول
  const p = normalizePhone(t);
  return p.ok ? { value: p.value } : { value: null, error: `رقم الواتساب «${cleanText(v)}» غير صالح` };
}

const PROGRAMS: [string, string | null][] = [
  ['تحفيظ', 'hifz'],
  ['قراءه عربيه', 'arabic_reading'],
  ['تثبيت', 'tathbeet'],
  ['تحسين تلاوه', 'tajweed_improvement'],
  ['دوره احكام', null],
  ['اخري', null],
];
/** البرنامج: الرمز في hifz_programs إن وُجد، وإلا null (تُحفظ التسمية كما كُتبت في form_program) */
export function parseProgram(v: string): { label: string | null; code: string | null } {
  const t = normName(v);
  if (!t) return { label: null, code: null };
  const hit = PROGRAMS.find(([k]) => normName(k) === t);
  return { label: cleanText(v), code: hit ? hit[1] : null };
}

export function parseDelivery(v: string): 'in_person' | 'online' | null | 'bad' {
  const t = normName(v);
  if (!t) return null;
  if (t === 'وجاهي') return 'in_person';
  if (t === 'الكتروني' || t === 'اونلاين') return 'online';
  return 'bad';
}

const AHKAM_MAP: [string, string | 'other'][] = [
  ['دوره القراءه العربيه', 'arabic_reading'],
  ['دوره تاهيليه', 'qualifying'],
  ['دوره عليا', 'advanced'],
  ['دوره تاهيل سند', 'sanad_qualification'],
  ['سند', 'sanad'],
  ['قراءات', 'qiraat'],
  ['اخري', 'other'],
];
/** الدورات الحاصل عليها (قائمة مفصولة بفاصلة): رموز ahkam_courses، و«أخرى» علم منفصل، والمجهول يُنبَّه إليه */
export function parseCourses(v: string): { ahkam: string[]; other: boolean; unknown: string[] } {
  const ahkam = new Set<string>();
  let other = false;
  const unknown: string[] = [];
  for (const part of cleanText(v).split(/[,،;؛]/).map((x) => x.trim()).filter(Boolean)) {
    const hit = AHKAM_MAP.find(([k]) => normName(k) === normName(part));
    if (!hit) unknown.push(part);
    else if (hit[1] === 'other') other = true;
    else ahkam.add(hit[1]);
  }
  return { ahkam: [...ahkam].sort(), other, unknown };
}

/** الخطة الشهرية بالأرباع (D148): صفحات لغير التثبيت، وأجزاء ×20 صفحة للتثبيت (كما في عنوان النموذج) */
export function planToQuarters(raw: unknown, programCode: string | null): { value: number | null; error?: string } {
  if (raw == null || raw === '') return { value: null };
  const t = latinDigits(cleanText(raw)).replace(',', '.');
  if (!/^\d+(\.\d+)?$/.test(t)) return { value: null, error: `الخطة «${cleanText(raw)}» ليست رقماً` };
  const n = Number(t);
  const pages = programCode === 'tathbeet' ? n * 20 : n;
  const quarters = Math.round(pages * 4);
  if (programCode === 'tathbeet' && n > 30) return { value: null, error: `خطة التثبيت ${n} جزءاً أكبر من 30` };
  if (quarters > 2400) return { value: null, error: `الخطة ${n} أكبر من الحد (600 صفحة)` };
  return { value: quarters };
}

export function parseJuz(raw: unknown): { value: number | null; error?: string } {
  if (raw == null || raw === '') return { value: null };
  const t = latinDigits(cleanText(raw));
  if (!/^\d+$/.test(t)) return { value: null, error: `عدد الأجزاء «${cleanText(raw)}» ليس عدداً صحيحاً` };
  const n = Number(t);
  return n > 30 ? { value: null, error: `عدد الأجزاء ${n} أكبر من 30` } : { value: n };
}

// ---------------------------------------------------------------- المراكز
export interface CenterRef {
  id: string;
  name: string;
}
// \b لا تعمل مع العربية: تُحذف كلمات التسمية (مركز/مدرسة/مقرأة) برمز رمز
const CENTER_NOISE = new Set(['مركز', 'مدرسه', 'مقراه']);
const centerKey = (n: string) =>
  normName(n)
    .replace(/\([^)]*\)/g, ' ')
    .split(' ')
    .filter((t) => t && !CENTER_NOISE.has(t))
    .join(' ');
/** اسم المركز في الملف ← المركز: مطابقة تامة بعد التطبيع، ثم احتواء كل كلمات الأقصر في الأطول بشرط الوحدانية */
export function resolveCenter(label: string, centers: CenterRef[]): CenterRef | null | 'ambiguous' {
  const k = centerKey(label);
  if (!k) return null;
  const exact = centers.filter((c) => centerKey(c.name) === k);
  if (exact.length === 1) return exact[0]!;
  if (exact.length > 1) return 'ambiguous';
  const toks = new Set(k.split(' '));
  const tokensOf = (c: CenterRef) => new Set(centerKey(c.name).split(' '));
  // اسم الملف أقصر من اسم المركز (فاطمة أم الدرداء ← فاطمة الزهراء أم الدرداء): يُقدَّم على العكس حتى لا يلتقط «أم الدرداء» مركزاً أطول
  const inside = centers.filter((c) => [...toks].every((t) => tokensOf(c).has(t)));
  if (inside.length > 1) {
    // مركزان بالاسم نفسه يفرّق بينهما قيد (بنين/بنات) كُتب بين قوسين: يُفضَّل من يحمل القيد نفسه، وإلا غير المقيَّد
    const qual = /(بنين|بنات)/.exec(normName(label))?.[1];
    const narrowed = inside.filter((c) => (qual ? normName(c.name).includes(qual) : !/(بنين|بنات)/.test(normName(c.name))));
    const pick = narrowed.length ? narrowed : inside.filter((c) => !/(بنين|بنات)/.test(normName(c.name)));
    if (pick.length === 1) return pick[0]!;
  }
  if (inside.length) return inside.length === 1 ? inside[0]! : 'ambiguous';
  const outside = centers.filter((c) => [...tokensOf(c)].every((t) => toks.has(t)));
  return outside.length === 1 ? outside[0]! : outside.length > 1 ? 'ambiguous' : null;
}

// ---------------------------------------------------------------- الصفوف
export interface FormRow {
  /** رقم الصف في Excel (للأخطاء): للمدموج رقم صف أحدث تسجيل */
  row: number;
  source_rows: number[];
  center_id: string;
  center_name: string;
  full_name: string;
  birth_date: string | null;
  gender: 'm' | 'f' | null;
  national_id: string | null;
  whatsapp: string | null;
  program_label: string | null;
  program_code: string | null;
  delivery_mode: 'in_person' | 'online' | null;
  juz: number | null;
  plan_quarters: number | null;
  ahkam: string[];
  other_courses: boolean;
  joined_at: string | null;
  teacher_name: string | null;
  submitted_at: string | null;
  warnings: string[];
}
export interface FormIssue {
  row: number;
  column: string;
  message: string;
}
export interface ParsedForm {
  rows: FormRow[];
  /** أخطاء تمنع الصف (الاسم أو المركز…) */
  errors: FormIssue[];
  /** تنبيهات: الصف يُستورد بدون الحقل المعيب */
  warnings: FormIssue[];
  /** التكرارات المدموجة داخل الملف (للتقرير) */
  merged: { kept: number; dropped: number[]; conflicts: string[] }[];
  totalRows: number;
}

const FIELD_FILLED: (keyof FormRow)[] = ['birth_date', 'gender', 'national_id', 'whatsapp', 'program_label', 'delivery_mode', 'juz', 'plan_quarters', 'joined_at', 'teacher_name'];

/** يحوّل شبكة الخلايا (الصف الأول عناوين) إلى صفوف مُتحقَّق منها ومدموجة. cells[i][j]: قيمة الخلية الخام (Date/number/string). */
export function parseStudentsForm(grid: unknown[][], centers: CenterRef[], today = new Date()): { ok: true; data: ParsedForm; unknown: string[] } | { ok: false; error: string } {
  if (grid.length < 2) return { ok: false, error: 'الملف لا يحوي صفوفاً بعد صف العناوين' };
  const { map, missing, unknown } = detectColumns((grid[0] ?? []).map((c) => cleanText(c)));
  if (missing.length) {
    return { ok: false, error: `الملف لا يطابق بنية «بيانات الطلاب»: أعمدة مطلوبة مفقودة: ${missing.join('، ')}${unknown.length ? ` (الأعمدة الموجودة: ${unknown.slice(0, 6).join('، ')}…)` : ''}` };
  }
  const get = (r: unknown[], k: FieldKey) => (map[k] === undefined ? undefined : r[map[k]!]);
  const errors: FormIssue[] = [];
  const warnings: FormIssue[] = [];
  const parsed: FormRow[] = [];
  const label = (k: FieldKey) => FORM_COLUMNS.find((c) => c.key === k)!.label;

  for (let i = 1; i < grid.length; i++) {
    const r = grid[i] ?? [];
    const rowNo = i + 1;
    if (r.every((c) => cleanText(c) === '')) continue; // صف فارغ تماماً: لا يُعدّ صفاً
    const name = cleanText(get(r, 'name'));
    const centerLabel = cleanText(get(r, 'center'));
    const bad = (col: FieldKey, message: string) => errors.push({ row: rowNo, column: label(col), message });
    const warn = (col: FieldKey, message: string, w: string[]) => {
      warnings.push({ row: rowNo, column: label(col), message });
      w.push(`${label(col)}: ${message}`);
    };
    if (name.length < 2 || name.length > 120) {
      bad('name', 'الاسم مطلوب (2 إلى 120 حرفاً)');
      continue;
    }
    const c = resolveCenter(centerLabel, centers);
    if (!centerLabel) {
      bad('center', 'المركز فارغ');
      continue;
    }
    if (c === null || c === 'ambiguous') {
      bad('center', c === 'ambiguous' ? `المركز «${centerLabel}» يطابق أكثر من مركز` : `المركز «${centerLabel}» غير موجود أو لا تملك صلاحية عليه`);
      continue;
    }
    const w: string[] = [];
    const birth = parseDate(get(r, 'birth'), today);
    if (birth.error) warn('birth', birth.error, w);
    const gender = parseGender(cleanText(get(r, 'gender')));
    if (gender === 'bad') warn('gender', `قيمة غير مفهومة «${cleanText(get(r, 'gender'))}»`, w);
    const nid = parseNationalId(get(r, 'national_id'));
    if (nid.error) warn('national_id', nid.error, w);
    const phone = parsePhone(get(r, 'whatsapp'));
    if (phone.error) warn('whatsapp', phone.error, w);
    const prog = parseProgram(cleanText(get(r, 'program')));
    const delivery = parseDelivery(cleanText(get(r, 'delivery')));
    if (delivery === 'bad') warn('delivery', `قيمة غير مفهومة «${cleanText(get(r, 'delivery'))}»`, w);
    const juz = parseJuz(get(r, 'juz'));
    if (juz.error) warn('juz', juz.error, w);
    const plan = planToQuarters(get(r, 'plan'), prog.code);
    if (plan.error) warn('plan', plan.error, w);
    const courses = parseCourses(cleanText(get(r, 'courses')));
    if (courses.unknown.length) warn('courses', `دورات غير معروفة لم تُحفظ: ${courses.unknown.join('، ')}`, w);
    const joined = parseDate(get(r, 'joined'), today);
    if (joined.error) warn('joined', joined.error, w);
    const ts = parseDate(get(r, 'submitted_at'), new Date(Date.UTC(2100, 0, 1)));

    parsed.push({
      row: rowNo,
      source_rows: [rowNo],
      center_id: c.id,
      center_name: c.name,
      full_name: name,
      birth_date: birth.value,
      gender: gender === 'bad' ? null : gender,
      national_id: nid.value,
      whatsapp: phone.value,
      program_label: prog.label,
      program_code: prog.code,
      delivery_mode: delivery === 'bad' ? null : delivery,
      juz: juz.value,
      plan_quarters: plan.value,
      ahkam: courses.ahkam,
      other_courses: courses.other,
      joined_at: joined.value,
      teacher_name: cleanText(get(r, 'teacher')) || null,
      submitted_at: ts.value ?? (get(r, 'submitted_at') instanceof Date ? (get(r, 'submitted_at') as Date).toISOString() : null),
      warnings: w,
    });
  }

  // ---- دمج المكرر داخل الملف: المركز + الاسم المطبَّع + الميلاد (المتوافق)؛ الأحدث تسجيلاً يحسم ويكمله الأقدم
  const groups: FormRow[][] = [];
  for (const row of parsed) {
    const key = `${row.center_id}|${normName(row.full_name)}`;
    const g = groups.find((x) => `${x[0]!.center_id}|${normName(x[0]!.full_name)}` === key && x.every((y) => !y.birth_date || !row.birth_date || y.birth_date === row.birth_date));
    if (g) g.push(row);
    else groups.push([row]);
  }
  const merged: ParsedForm['merged'] = [];
  const rows: FormRow[] = [];
  for (const g of groups) {
    if (g.length === 1) {
      rows.push(g[0]!);
      continue;
    }
    const sorted = [...g].sort((a, b) => (a.submitted_at ?? '').localeCompare(b.submitted_at ?? '') || a.row - b.row);
    const latest = sorted[sorted.length - 1]!;
    const out: FormRow = { ...latest, source_rows: sorted.map((x) => x.row), warnings: [...latest.warnings] };
    const conflicts: string[] = [];
    for (const k of FIELD_FILLED) {
      for (const older of [...sorted].reverse().slice(1)) {
        const ov = older[k];
        if (ov == null || ov === '') continue;
        if (out[k] == null || out[k] === '') (out as unknown as Record<string, unknown>)[k] = ov;
        else if (out[k] !== ov && k !== 'teacher_name') conflicts.push(`${k} (صف ${older.row}: ${String(ov)} ← صف ${latest.row}: ${String(out[k])})`);
      }
    }
    out.ahkam = [...new Set(sorted.flatMap((x) => x.ahkam))].sort();
    out.other_courses = sorted.some((x) => x.other_courses);
    out.warnings = [...new Set(sorted.flatMap((x) => x.warnings))];
    out.warnings.push(`تكرار في الملف: الصفوف ${sorted.map((x) => x.row).join('، ')} دُمجت في صف واحد (يُعتمد الأحدث)${conflicts.length ? `؛ تعارض: ${conflicts.join('؛ ')}` : ''}`);
    rows.push(out);
    merged.push({ kept: latest.row, dropped: sorted.filter((x) => x !== latest).map((x) => x.row), conflicts });
  }

  // ---- هوية واحدة لصفّين مختلفين في الملف (إخوة بهوية الأب أو خطأ إدخال): لا تُحفظ لأيٍّ منهما
  const byId = new Map<string, FormRow[]>();
  for (const row of rows) if (row.national_id) byId.set(row.national_id, [...(byId.get(row.national_id) ?? []), row]);
  for (const [id, list] of byId) {
    if (list.length < 2) continue;
    for (const row of list) {
      const msg = `رقم الهوية …${id.slice(-4)} مكرر لطلاب مختلفين في الملف (صفوف ${list.map((x) => x.row).join('، ')}): لم يُحفظ لأيٍّ منهم`;
      row.warnings.push(`${label('national_id')}: ${msg}`);
      warnings.push({ row: row.row, column: label('national_id'), message: msg });
      row.national_id = null;
    }
  }
  return { ok: true, data: { rows, errors, warnings, merged, totalRows: grid.slice(1).filter((r) => !(r ?? []).every((c) => cleanText(c) === '')).length }, unknown };
}

/** اسم الدخول للحساب الجديد من رقم الهوية (D170) */
export function usernameFor(row: Pick<FormRow, 'national_id'>): string | null {
  return row.national_id && /^\d{9,14}$/.test(row.national_id) ? row.national_id : null;
}
