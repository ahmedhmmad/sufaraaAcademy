// ملف بيانات الطلاب الشامل (D173، spec/71 م-2): قالب Excel لكل حلقة معبَّأ بما في النظام وبأفضل استنتاج من التقارير
// المستوردة، يصححه المعلم أو المشرف ويرفعه؛ والرفع يتحقق صفاً صفاً ويعرض «قبل/بعد» قبل الحفظ.
// الحفظ بدالتي الطالب الموحَّدتين (save_student وsave_student_progress) بصلاحيات الرافع نفسه.
import type ExcelJS from 'exceljs';
import { BRAND, argb } from '@/lib/brand';
import { latinDigits } from '@/lib/identity';
import { normalizePhone } from '@/lib/phone';
import { pagesToQuarters } from '@/lib/quarters';
import { positionOf, quranIndex, SURAHS } from '@/lib/quran';
import { parseNotesRange, surahFromName } from '@/lib/reports/notes-range';
import { isoDate } from './followup-sheet';

export type Direction = 'asc' | 'desc';

/** تسميات الأكاديمية للاتجاه (كما في شاشة الطالب) */
export const DIRECTION_LABEL: Record<Direction, string> = {
  asc: 'تنازلي (من الفاتحة نزولاً)',
  desc: 'تصاعدي (من الناس صعوداً)',
};
const GENDER_LABEL: Record<'m' | 'f', string> = { m: 'ذكر', f: 'أنثى' };

/** صف الطالب كما في النظام (للتعبئة والمقارنة) */
export interface SheetStudent {
  student_id: string;
  full_name: string;
  national_id: string | null; // مقنَّع «******1234» أو null
  birth_date: string | null;
  gender: 'm' | 'f' | null;
  guardian_phone: string | null;
  whatsapp: string | null;
  program: string | null; // رمز برنامج التحفيظ
  direction: Direction | null;
  start_juz: number | null;
  last_idx: number | null;
  memorized_juz: number | null;
  plan_quarters: number | null;
  /** يُرى ويُعدَّل الحفظ (students.edit_progress) */
  can_progress: boolean;
}

export interface SheetMeta {
  circle: { id: string; name: string; type: 'hifz' | 'course' };
  center: string;
  programs: { code: string; name: string }[];
}

/** ما يُستنتج من ملاحظات التقارير المستوردة، وأسباب الشك */
export interface Inference {
  direction: Direction | null;
  last_idx: number | null;
  last_surah: number | null;
  reasons: string[];
}

export interface NoteRow {
  period: string;
  notes: string | null;
}

/**
 * الاتجاه من تتابع السور في نطاقات الأشهر (صوت لكل نطاق بين سورتين مختلفتين، وصوت لكل انتقال بين شهرين)،
 * وآخر موضع من آخر نطاق. «تصاعدي من الناس» (desc) = أرقام السور تنقص مع الوقت.
 */
export function inferFromNotes(rows: NoteRow[]): Inference {
  const reasons: string[] = [];
  let asc = 0;
  let desc = 0;
  let prevSurah: number | null = null;
  let last: { idx: number | null; surah: number | null; period: string } | null = null;
  for (const r of [...rows].sort((a, b) => a.period.localeCompare(b.period))) {
    const nr = parseNotesRange(r.notes);
    if (!nr) continue;
    const fs = surahFromName(nr.from.surah);
    const ts = surahFromName(nr.to.surah);
    // داخل الشهر: من سورة إلى أخرى
    if (fs && ts && fs.number !== ts.number) {
      if (ts.number > fs.number) asc++;
      else desc++;
    }
    if (ts) {
      // بين شهرين: سورة النهاية انتقلت إلى سورة أخرى
      if (prevSurah != null && ts.number !== prevSurah) {
        if (ts.number > prevSurah) asc++;
        else desc++;
      }
      prevSurah = ts.number;
      last = { idx: nr.to.ayah != null ? quranIndex(ts.number, nr.to.ayah) : null, surah: ts.number, period: r.period };
    }
    if (nr.issues.length) reasons.push(`تقرير ${r.period.slice(0, 7)}: ${nr.issues[0]}`);
  }
  let direction: Direction | null = null;
  if (asc > desc) direction = 'asc';
  else if (desc > asc) direction = 'desc';
  if (asc && desc) reasons.push('الاتجاه متعارض في التقارير: تأكد منه');
  if (!asc && !desc) reasons.push('لا يُستنتج الاتجاه من التقارير: تأكد منه');
  if (last && last.idx == null) reasons.push(`آخر موضع (${SURAHS[last.surah! - 1]!.name}) بلا رقم آية: أكمله`);
  if (!last) reasons.push('لا موضع في التقارير: اكتب آخر سورة وآية');
  return { direction, last_idx: last?.idx ?? null, last_surah: last?.surah ?? null, reasons };
}

// ---------------------------------------------------------------- الأعمدة
export const COLUMNS = [
  { key: 'student_id', header: 'المعرّف (لا يُعدَّل)', width: 6 },
  { key: 'n', header: 'م', width: 6 },
  { key: 'full_name', header: 'الاسم الرباعي', width: 32 },
  { key: 'national_id', header: 'رقم الهوية', width: 16 },
  { key: 'birth_date', header: 'تاريخ الميلاد\n(سنة-شهر-يوم)', width: 16 },
  { key: 'gender', header: 'الجنس', width: 10 },
  { key: 'guardian_phone', header: 'جوال ولي الأمر', width: 18 },
  { key: 'whatsapp', header: 'واتساب الطالب', width: 18 },
  { key: 'program', header: 'البرنامج', width: 18 },
  { key: 'direction', header: 'اتجاه الحفظ', width: 26 },
  { key: 'start_juz', header: 'جزء البداية', width: 10 },
  { key: 'last_surah', header: 'آخر سورة\nوصلها', width: 16 },
  { key: 'last_ayah', header: 'آخر آية\nوصلها', width: 10 },
  { key: 'memorized_juz', header: 'الأجزاء\nالمحفوظة', width: 10 },
  { key: 'plan_pages', header: 'خطة الشهر\n(صفحات)', width: 12 },
  { key: 'review', header: 'ملاحظات المراجعة\n(للقراءة فقط)', width: 46 },
] as const;
type ColKey = (typeof COLUMNS)[number]['key'];
const COL = Object.fromEntries(COLUMNS.map((c, i) => [c.key, i + 1])) as Record<ColKey, number>;
const HEADER_ROW = 3;

const phone00 = (p: string | null) => (p ? p.replace(/^\+/, '00') : '');
const pagesText = (q: number | null) => (q == null ? '' : String(Math.round((q / 4) * 100) / 100));

export const INSTRUCTIONS: string[] = [
  'ملف بيانات طلاب الحلقة — اقرأ قبل التعديل',
  '1. عدّل البيانات في ورقة «بيانات الطلاب» فقط، ثم ارفع الملف من صفحة الحلقة نفسها (ملف بيانات الطلاب ← رفع).',
  '2. لا تعدّل عمود «المعرّف» ولا تحذفه، ولا تغيّر ترتيب الأعمدة أو عناوينها. لا تُضف طلاباً جدداً هنا: أضفهم من صفحة الحلقة.',
  '3. الخانة الفارغة تُبقي القيمة القائمة كما هي؛ فلا تمسح خانة لتمحو قيمتها.',
  '4. الجنس والبرنامج واتجاه الحفظ وآخر سورة: اختر من القائمة المنسدلة.',
  '5. اتجاه الحفظ: «تنازلي (من الفاتحة نزولاً)» لمن بدأ من الفاتحة، و«تصاعدي (من الناس صعوداً)» لمن بدأ من جزء عمّ.',
  '6. جزء البداية: الجزء الذي بدأ منه الحفظ (1 إلى 30). آخر سورة وآية: آخر ما سمّعه الطالب حفظاً جديداً.',
  '7. الأجزاء المحفوظة: عدد الأجزاء المتقنة (0 إلى 30). خطة الشهر: عدد الصفحات المطلوبة هذا الشهر (كسور الربع مقبولة: 12.5).',
  '8. الجوال: مثل 0599123456 أو 00970599123456. تاريخ الميلاد: 2014-03-25.',
  '9. رقم الهوية يظهر مقنَّعاً (******1234)؛ اتركه كما هو، أو اكتب الرقم كاملاً لتصحيحه.',
  '10. عمود «ملاحظات المراجعة» يذكر ما استنتجه النظام من تقارير أكتوبر وما بعده ويحتاج تأكيدك (الاتجاه، آخر موضع، أخطاء في أسماء السور).',
  '    تنبيه: ما عبّأه النظام استنتاجاً يُحفظ عند الرفع كما هو إن لم تغيّره؛ فراجع الاتجاه وجزء البداية وآخر موضع لكل طالب قبل الرفع.',
  '11. عند الرفع: يعرض النظام كل تغيير «قبل ← بعد» والأخطاء برقم الصف، ولا يحفظ صفاً فيه خطأ حتى تصححه.',
];

/** القالب: ورقة البيانات، وورقة التعليمات، وورقة قوائم مخفية للقوائم المنسدلة */
export function buildStudentsWorkbook(Excel: typeof ExcelJS, meta: SheetMeta, rows: SheetStudent[], infer: Map<string, Inference>): ExcelJS.Workbook {
  const navy = { argb: argb(BRAND.navy) };
  const edge = { style: 'thin' as const, color: navy };
  const border: Partial<ExcelJS.Borders> = { top: edge, left: edge, bottom: edge, right: edge };
  const center: Partial<ExcelJS.Alignment> = { horizontal: 'center', vertical: 'middle', wrapText: true, readingOrder: 'rtl' };
  const wb = new Excel.Workbook();
  const ws = wb.addWorksheet('بيانات الطلاب', { views: [{ rightToLeft: true, state: 'frozen', ySplit: HEADER_ROW, xSplit: 3 }] });
  const help = wb.addWorksheet('تعليمات', { views: [{ rightToLeft: true }] });
  const lists = wb.addWorksheet('قوائم', { state: 'veryHidden' });

  ws.columns = COLUMNS.map((c) => ({ width: c.width }));
  ws.getColumn(COL.student_id).hidden = true;
  const last = COLUMNS.length;
  ws.mergeCells(1, 2, 1, last);
  const title = ws.getCell(1, 2);
  title.value = `ملف بيانات طلاب: ${meta.circle.name} — ${meta.center}`;
  title.font = { bold: true, size: 16, color: navy };
  title.alignment = center;
  ws.getRow(1).height = 28;
  ws.mergeCells(2, 2, 2, last);
  const sub = ws.getCell(2, 2);
  sub.value = 'اقرأ ورقة «تعليمات» قبل التعديل. الخانة الفارغة تُبقي القيمة القائمة.';
  sub.font = { bold: true, color: { argb: argb(BRAND.goldText) } };
  sub.alignment = center;

  const head = ws.getRow(HEADER_ROW);
  head.values = COLUMNS.map((c) => c.header);
  head.height = 40;
  head.eachCell((c) => {
    c.font = { bold: true, size: 14, color: navy };
    c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.gold) } };
    c.alignment = center;
    c.border = border;
  });

  const programName = new Map(meta.programs.map((p) => [p.code, p.name]));
  rows.forEach((s, i) => {
    const inf = infer.get(s.student_id);
    const lastIdx = s.last_idx ?? inf?.last_idx ?? null;
    const pos = lastIdx ? positionOf(lastIdx) : null;
    const lastSurah = pos?.surah.name ?? (inf?.last_surah ? SURAHS[inf.last_surah - 1]!.name : '');
    // الاتجاه في النظام افتراضي في الغالب (تصاعدي من الجزء 1 لمعظم الطلاب، spec/71 §2)؛ فالمستنتج من التقارير
    // مقدَّم عليه إن اختلفا، ويُذكر الاثنان في ملاحظات المراجعة
    const dir = inf?.direction ?? s.direction ?? null;
    const review: string[] = [];
    if (!s.can_progress) review.push('لا تملك تعديل الحفظ: أعمدته تُتجاهل عند الرفع');
    if (s.direction == null && inf?.direction) review.push('الاتجاه مستنتج من التقارير');
    if (s.direction && inf?.direction && inf.direction !== s.direction) {
      review.push(`في النظام: ${DIRECTION_LABEL[s.direction]}، والتقارير تشير إلى: ${DIRECTION_LABEL[inf.direction]} (المعبَّأ): تأكد`);
    }
    if (s.last_idx == null && inf?.last_idx) review.push('آخر موضع مستنتج من التقارير');
    if (inf) review.push(...inf.reasons);
    const row = ws.getRow(HEADER_ROW + 1 + i);
    const v: Record<ColKey, string | number> = {
      student_id: s.student_id,
      n: i + 1,
      full_name: s.full_name,
      national_id: s.national_id ?? '',
      birth_date: s.birth_date ?? '',
      gender: s.gender ? GENDER_LABEL[s.gender] : '',
      guardian_phone: phone00(s.guardian_phone),
      whatsapp: phone00(s.whatsapp),
      program: s.program ? (programName.get(s.program) ?? s.program) : '',
      direction: dir ? DIRECTION_LABEL[dir] : '',
      // جزء البداية يتبع الاتجاه المعبَّأ إن خالف ما في النظام (الافتراضي: 30 للتصاعدي من الناس، و1 للتنازلي)
      start_juz: dir && dir === s.direction && s.start_juz != null ? s.start_juz : dir === 'desc' ? 30 : dir === 'asc' ? 1 : (s.start_juz ?? ''),
      last_surah: lastSurah,
      last_ayah: pos?.ayah ?? '',
      memorized_juz: s.memorized_juz ?? '',
      plan_pages: pagesText(s.plan_quarters),
      review: review.join(' · '),
    };
    row.values = COLUMNS.map((c) => v[c.key]);
    row.height = 24;
    row.eachCell({ includeEmpty: true }, (c, col) => {
      if (col > last) return;
      c.font = { bold: col === COL.full_name, size: 14, color: navy };
      c.alignment = col === COL.full_name || col === COL.review ? { ...center, horizontal: 'right' } : center;
      c.border = border;
      // نص لا أرقام: الجوال والهوية والتاريخ لا تتحول (00 تبقى)
      if ([COL.national_id, COL.birth_date, COL.guardian_phone, COL.whatsapp].includes(col)) c.numFmt = '@';
      if (i % 2 === 1) c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.navyLight) } };
      if (col === COL.review && c.value) c.font = { size: 12, color: { argb: argb(BRAND.goldText) } };
    });
  });

  // القوائم المنسدلة
  lists.getColumn(1).values = ['ذكر', 'أنثى'];
  lists.getColumn(2).values = meta.programs.map((p) => p.name);
  lists.getColumn(3).values = [DIRECTION_LABEL.asc, DIRECTION_LABEL.desc];
  lists.getColumn(4).values = SURAHS.map((s) => s.name);
  const first = HEADER_ROW + 1;
  const end = HEADER_ROW + Math.max(rows.length, 1) + 50;
  const list = (col: number, ref: string) => {
    for (let r = first; r <= end; r++) {
      ws.getCell(r, col).dataValidation = { type: 'list', allowBlank: true, formulae: [ref], showErrorMessage: true, errorTitle: 'قيمة غير مسموحة', error: 'اختر من القائمة' };
    }
  };
  list(COL.gender, `'قوائم'!$A$1:$A$2`);
  if (meta.programs.length) list(COL.program, `'قوائم'!$B$1:$B$${meta.programs.length}`);
  list(COL.direction, `'قوائم'!$C$1:$C$2`);
  list(COL.last_surah, `'قوائم'!$D$1:$D$114`);
  for (let r = first; r <= end; r++) {
    ws.getCell(r, COL.start_juz).dataValidation = { type: 'whole', operator: 'between', allowBlank: true, formulae: [1, 30], showErrorMessage: true, error: 'من 1 إلى 30' };
    ws.getCell(r, COL.memorized_juz).dataValidation = { type: 'whole', operator: 'between', allowBlank: true, formulae: [0, 30], showErrorMessage: true, error: 'من 0 إلى 30' };
    ws.getCell(r, COL.last_ayah).dataValidation = { type: 'whole', operator: 'between', allowBlank: true, formulae: [1, 286], showErrorMessage: true, error: 'رقم آية' };
  }

  help.getColumn(1).width = 120;
  INSTRUCTIONS.forEach((t, i) => {
    const c = help.getCell(i + 1, 1);
    c.value = t;
    c.font = { bold: i === 0, size: i === 0 ? 16 : 14, color: i === 0 ? navy : { argb: argb(BRAND.ink) } };
    c.alignment = { horizontal: 'right', vertical: 'middle', wrapText: true, readingOrder: 'rtl' };
    help.getRow(i + 1).height = i === 0 ? 30 : 36;
  });
  return wb;
}

// ---------------------------------------------------------------- القراءة
export interface SheetRow {
  row: number;
  student_id: string;
  cells: Record<ColKey, string>;
}

/** grid: صفوف الورقة نصوصاً، والصف الأول رقمه 1. الأعمدة بعناوينها (لا بترتيبها) */
export function parseStudentsGrid(grid: string[][]): { rows: SheetRow[] } | { error: string } {
  const norm = (s: string) => s.replace(/\s+/g, ' ').trim();
  const headerAt = grid.findIndex((r) => r.some((c) => norm(c) === norm(COLUMNS[2].header)));
  if (headerAt < 0) return { error: 'هذا ليس ملف بيانات الطلاب: لم أجد عمود «الاسم الرباعي». نزّل القالب من صفحة الحلقة.' };
  const header = grid[headerAt]!.map(norm);
  const pos = {} as Record<ColKey, number>;
  for (const c of COLUMNS) {
    const i = header.indexOf(norm(c.header));
    if (i < 0) return { error: `عمود «${norm(c.header)}» مفقود أو تغيّر عنوانه: نزّل القالب من جديد` };
    pos[c.key] = i;
  }
  const rows: SheetRow[] = [];
  for (let r = headerAt + 1; r < grid.length; r++) {
    const line = grid[r]!;
    const id = (line[pos.student_id] ?? '').trim();
    const name = (line[pos.full_name] ?? '').trim();
    if (!id && !name) continue;
    const cells = {} as Record<ColKey, string>;
    for (const c of COLUMNS) cells[c.key] = (line[pos[c.key]] ?? '').trim();
    rows.push({ row: r + 1, student_id: id, cells });
  }
  return { rows };
}

/** نص خلية Excel (التاريخ ISO، والنص الغني نصاً) */
export function cellText(v: ExcelJS.CellValue): string {
  if (v == null) return '';
  if (v instanceof Date) return v.toISOString().slice(0, 10);
  if (typeof v === 'object') {
    if ('richText' in v) return v.richText.map((t) => t.text).join('');
    if ('text' in v) return String(v.text);
    if ('result' in v) return v.result == null ? '' : String(v.result);
    return '';
  }
  return String(v);
}

export async function parseStudentsFile(file: File) {
  if (file.size > 5 * 1024 * 1024) return { error: 'الملف أكبر من 5 ميغابايت' };
  const ExcelJS = (await import('exceljs')).default;
  const wb = new ExcelJS.Workbook();
  try {
    await wb.xlsx.load(await file.arrayBuffer());
  } catch {
    return { error: 'تعذّرت قراءة الملف: تأكد أنه ملف Excel (.xlsx) سليم' };
  }
  const ws = wb.getWorksheet('بيانات الطلاب') ?? wb.worksheets[0];
  if (!ws) return { error: 'الملف بلا أوراق' };
  const grid: string[][] = [];
  for (let r = 1; r <= Math.min(ws.rowCount, 400); r++) {
    const row: string[] = [];
    for (let c = 1; c <= Math.min(ws.columnCount, 30); c++) row.push(cellText(ws.getRow(r).getCell(c).value));
    grid.push(row);
  }
  return parseStudentsGrid(grid);
}

// ---------------------------------------------------------------- التحقق والمقارنة
export interface Change {
  field: string;
  before: string;
  after: string;
}

export interface RowPlan {
  row: number;
  student_id: string;
  name: string;
  errors: string[];
  /** تنبيهات لا تمنع الحفظ (مثل سورة بلا آية: يُحفظ الصف ويبقى الموضع حتى تُكتب الآية) */
  warnings: string[];
  changes: Change[];
  /** معاملات save_student (null = بلا تغيير في البيانات) */
  student: Record<string, unknown> | null;
  /** معاملات save_student_progress (null = بلا تغيير في الحفظ) */
  progress: Record<string, unknown> | null;
  /** رقم الهوية الجديد (null = بلا تغيير) */
  national_id: string | null;
}

const show = (v: unknown) => (v == null || v === '' ? '—' : String(v));

/** يقارن كل صف بما في النظام، ويجمع الأخطاء والتغييرات ومعاملات الحفظ. لا يحفظ شيئاً. */
export function planRows(rows: SheetRow[], current: SheetStudent[], meta: SheetMeta): RowPlan[] {
  const byId = new Map(current.map((s) => [s.student_id, s]));
  const seen = new Set<string>();
  const programByName = new Map(meta.programs.map((p) => [p.name.trim(), p.code]));
  const programName = new Map(meta.programs.map((p) => [p.code, p.name]));
  return rows.map((r) => {
    const c = r.cells;
    const errors: string[] = [];
    const warnings: string[] = [];
    const changes: Change[] = [];
    const s = byId.get(r.student_id);
    const plan: RowPlan = { row: r.row, student_id: r.student_id, name: c.full_name || s?.full_name || '', errors, warnings, changes, student: null, progress: null, national_id: null };
    if (!s) {
      errors.push(r.student_id ? 'الطالب ليس في هذه الحلقة (أو عُدّل «المعرّف»)' : 'صف بلا معرّف: أضف الطلاب الجدد من صفحة الحلقة لا من الملف');
      return plan;
    }
    if (seen.has(r.student_id)) {
      errors.push('الطالب مكرر في الملف');
      return plan;
    }
    seen.add(r.student_id);

    // ---- البيانات (save_student)
    const name = c.full_name.replace(/\s+/g, ' ').trim();
    if (name && name.length < 2) errors.push('الاسم قصير');
    let gender = s.gender;
    if (c.gender) {
      const g = c.gender === 'ذكر' ? 'm' : c.gender === 'أنثى' ? 'f' : null;
      if (!g) errors.push(`الجنس «${c.gender}»: اختر ذكر أو أنثى`);
      else gender = g;
    }
    if (!gender) errors.push('الجنس مطلوب');
    let birth: string | null = null;
    if (c.birth_date) {
      birth = isoDate(c.birth_date);
      if (!birth || birth >= new Date().toISOString().slice(0, 10) || birth < '1900-01-01') errors.push(`تاريخ الميلاد «${c.birth_date}» غير صالح (مثل 2014-03-25)`);
    }
    const phone = (label: string, raw: string, cur: string | null) => {
      if (!raw) return null;
      const p = normalizePhone(raw);
      if (!p.ok) {
        errors.push(`${label} «${raw}» غير صالح (مثل 0599123456)`);
        return null;
      }
      return p.value !== cur ? p.value : null;
    };
    const gp = phone('جوال ولي الأمر', c.guardian_phone, s.guardian_phone);
    const wa = phone('واتساب الطالب', c.whatsapp, s.whatsapp);
    let program: string | null = null;
    if (c.program && meta.circle.type === 'hifz') {
      const code = programByName.get(c.program.trim());
      if (!code) errors.push(`البرنامج «${c.program}»: اختر من القائمة`);
      else if (code !== s.program) program = code;
    }
    let memorized: number | null = null;
    if (c.memorized_juz) {
      const n = Number(latinDigits(c.memorized_juz));
      if (!Number.isInteger(n) || n < 0 || n > 30) errors.push(`الأجزاء المحفوظة «${c.memorized_juz}»: من 0 إلى 30`);
      else if (n !== s.memorized_juz) memorized = n;
    }
    let planQ: number | null = null;
    if (c.plan_pages) {
      const q = pagesToQuarters(latinDigits(c.plan_pages));
      if (q === null || !Number.isInteger(q)) errors.push(`خطة الشهر «${c.plan_pages}»: عدد صفحات بمضاعفات الربع`);
      else if (q !== s.plan_quarters) planQ = q;
    }
    // الهوية: المقنَّعة («******») تعني بلا تغيير
    const nid = latinDigits(c.national_id).replace(/[\s\-_.]/g, '');
    if (nid && !nid.startsWith('*')) {
      if (!/^[0-9A-Za-z]{4,30}$/.test(nid)) errors.push(`رقم الهوية «${c.national_id}»: أرقام وحروف لاتينية (4 إلى 30)`);
      else plan.national_id = nid;
    }

    const nameChanged = !!name && name !== s.full_name;
    const birthChanged = !!birth && birth !== s.birth_date;
    if (nameChanged) changes.push({ field: 'الاسم', before: s.full_name, after: name });
    if (gender !== s.gender) changes.push({ field: 'الجنس', before: show(s.gender && GENDER_LABEL[s.gender]), after: show(gender && GENDER_LABEL[gender]) });
    if (birthChanged) changes.push({ field: 'تاريخ الميلاد', before: show(s.birth_date), after: birth! });
    if (gp) changes.push({ field: 'جوال ولي الأمر', before: show(phone00(s.guardian_phone)), after: phone00(gp) });
    if (wa) changes.push({ field: 'واتساب الطالب', before: show(phone00(s.whatsapp)), after: phone00(wa) });
    if (program) changes.push({ field: 'البرنامج', before: show(s.program && (programName.get(s.program) ?? s.program)), after: programName.get(program) ?? program });
    if (memorized != null) changes.push({ field: 'الأجزاء المحفوظة', before: show(s.memorized_juz), after: String(memorized) });
    if (planQ != null) changes.push({ field: 'خطة الشهر', before: show(pagesText(s.plan_quarters)), after: pagesText(planQ) });
    if (plan.national_id) changes.push({ field: 'رقم الهوية', before: show(s.national_id), after: `******${plan.national_id.slice(-4)}` });
    if (nameChanged || gender !== s.gender || birthChanged || gp || wa || program || memorized != null || planQ != null) {
      plan.student = {
        p_student: s.student_id,
        p_full_name: name || s.full_name,
        p_gender: gender,
        p_program: program,
        p_whatsapp: wa,
        p_guardian_phone: gp,
        p_plan_quarters: planQ,
        p_birth_date: birthChanged ? birth : null,
        p_memorized_juz: memorized,
      };
    }

    // ---- الحفظ (save_student_progress): لمن له الصلاحية، ولبرامج التحفيظ
    if (s.can_progress && meta.circle.type === 'hifz') {
      let dir: Direction | null = null;
      if (c.direction) {
        dir = c.direction === DIRECTION_LABEL.asc ? 'asc' : c.direction === DIRECTION_LABEL.desc ? 'desc' : null;
        if (!dir) errors.push(`اتجاه الحفظ «${c.direction}»: اختر من القائمة`);
      }
      let juz: number | null = null;
      if (c.start_juz) {
        const n = Number(latinDigits(c.start_juz));
        if (!Number.isInteger(n) || n < 1 || n > 30) errors.push(`جزء البداية «${c.start_juz}»: من 1 إلى 30`);
        else juz = n;
      }
      let lastIdx: number | null = null;
      if (c.last_surah) {
        const su = surahFromName(c.last_surah);
        if (!su) errors.push(`آخر سورة «${c.last_surah}»: اختر من القائمة`);
        else if (!c.last_ayah) warnings.push(`آخر موضع لا يُحفظ حتى تُكتب الآية في سورة ${su.name} (1 إلى ${su.count})`);
        else {
          lastIdx = quranIndex(su.number, Number(latinDigits(c.last_ayah)));
          if (lastIdx === null) errors.push(`آخر آية «${c.last_ayah}» خارج سورة ${su.name} (آياتها ${su.count})`);
        }
      } else if (c.last_ayah) errors.push('آخر آية بلا سورة: اختر السورة');
      const dirChanged = dir != null && dir !== s.direction;
      const juzChanged = juz != null && juz !== s.start_juz;
      const posChanged = lastIdx != null && lastIdx !== s.last_idx;
      if (dirChanged) changes.push({ field: 'اتجاه الحفظ', before: show(s.direction && DIRECTION_LABEL[s.direction]), after: DIRECTION_LABEL[dir!] });
      if (juzChanged) changes.push({ field: 'جزء البداية', before: show(s.start_juz), after: String(juz) });
      if (posChanged) {
        const b = s.last_idx ? positionOf(s.last_idx) : null;
        const a = positionOf(lastIdx!)!;
        changes.push({ field: 'آخر موضع', before: b ? `${b.surah.name} ${b.ayah}` : '—', after: `${a.surah.name} ${a.ayah}` });
      }
      if (dirChanged || juzChanged || posChanged) {
        plan.progress = {
          p_student: s.student_id,
          p_direction: dirChanged || juzChanged ? (dir ?? s.direction) : null,
          p_start_juz: dirChanged || juzChanged ? (juz ?? s.start_juz ?? (dir === 'desc' ? 30 : 1)) : null,
          p_last_idx: posChanged ? lastIdx : null,
        };
      }
    }
    if (errors.length) {
      plan.student = null;
      plan.progress = null;
      plan.national_id = null;
    }
    return plan;
  });
}
