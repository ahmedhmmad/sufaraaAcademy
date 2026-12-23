// قوالب Excel لاستيراد نتائج اختبار ودرجات دورة (4E، D96). القالب يُولَّد لاختبار أو دورة بعينها،
// ومعرّف الطالب في عمود مخفي، ومعرّف الاختبار أو الدورة في ورقة meta، فلا يُستعمل ملف لغير ما نُزِّل له.
import { argb, BRAND } from '@/lib/brand';
import { sha256Hex } from './work-xlsx';

export type ResultsKind = 'exam_results' | 'course_grades';
export interface ResultsColumn {
  key: string;
  label: string;
  max: number;
}
export interface ResultsTemplate {
  kind: ResultsKind;
  targetId: string;
  title: string;
  columns: ResultsColumn[];
  /** بلا خصم (spec/120): لا عمودي أخطاء وتنبيهات */
  penalties?: boolean;
  students: { id: string; name: string }[];
}
export interface ParsedResultRow {
  row: number;
  student_id: string;
  values: Record<string, number | null>;
  mistakes?: number;
  hesitations?: number;
}

const DATA = 'الدرجات';
const HELP = 'تعليمات';
const META = 'meta';
const VERSION = 'results-v1';

async function excel() {
  return (await import('exceljs')).default;
}

const withPenalties = (t: Pick<ResultsTemplate, 'kind' | 'penalties'>) => t.kind === 'exam_results' && t.penalties !== false;

const headers = (t: Pick<ResultsTemplate, 'kind' | 'columns' | 'penalties'>) => [
  'المعرّف',
  'الطالب',
  ...t.columns.map((c) => `${c.label} (من ${c.max})`),
  ...(withPenalties(t) ? ['الأخطاء', 'التنبيهات'] : []),
];

export async function buildResultsTemplate(t: ResultsTemplate) {
  const ExcelJS = await excel();
  const wb = new ExcelJS.Workbook();
  const ws = wb.addWorksheet(DATA, { views: [{ rightToLeft: true, state: 'frozen', ySplit: 1 }] });
  const head = headers(t);
  ws.columns = head.map((header, i) => ({ header, width: i === 1 ? 30 : 16 }));
  ws.getColumn(1).hidden = true;
  const border = { style: 'thin' as const, color: { argb: argb(BRAND.navy) } };
  const borders = { top: border, bottom: border, left: border, right: border };
  const hr = ws.getRow(1);
  hr.eachCell((c) => {
    c.font = { bold: true, color: { argb: argb(BRAND.navy) } };
    c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.gold) } };
    c.border = borders;
    c.alignment = { horizontal: 'center', vertical: 'middle', wrapText: true };
  });
  t.students.forEach((s, i) => {
    const row = ws.addRow([s.id, s.name]);
    for (let c = 1; c <= head.length; c++) {
      const cell = row.getCell(c);
      cell.border = borders;
      if (i % 2) cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.navyLight) } };
      if (c === 2) cell.font = { bold: true, color: { argb: argb(BRAND.navy) } };
      else if (c > 2) cell.alignment = { horizontal: 'center' };
    }
    t.columns.forEach((col, k) => {
      row.getCell(3 + k).dataValidation = { type: 'decimal', operator: 'between', allowBlank: true, formulae: [0, col.max], showErrorMessage: true, error: `بين 0 و${col.max}` };
    });
  });
  const help = wb.addWorksheet(HELP, { views: [{ rightToLeft: true }] });
  [
    `قالب ${t.kind === 'exam_results' ? 'نتائج الاختبار' : 'درجات الدورة'}: ${t.title}`,
    `اكتب الدرجات في ورقة «${DATA}» فقط، ولا تغيّر أسماء الأعمدة ولا ترتيب الطلاب ولا العمود المخفي.`,
    'كل درجة بين 0 والدرجة العظمى المكتوبة في رأس عمودها.',
    t.kind === 'exam_results'
      ? 'اترك صف الطالب فارغاً إن لم يُختبر، فلا يُستورد. والصف المكتوب يلزم فيه كل البنود.'
      : 'الخلية الفارغة تُبقي الدرجة المرصودة كما هي، إلا إن اخترت «مسح الدرجات للخلايا الفارغة» عند الرفع.',
    'المجموع والتقدير يحسبهما النظام، ولا يُقرآن من الملف.',
    'يُرفض الملف كله إن وُجد فيه صف خاطئ: صحّح وأعد الرفع.',
  ].forEach((l) => help.addRow([l]));
  help.getColumn(1).width = 100;
  const meta = wb.addWorksheet(META);
  meta.addRow([VERSION, t.kind, t.targetId]);
  meta.state = 'veryHidden';
  return wb;
}

function cellText(v: unknown): string {
  if (v == null) return '';
  if (typeof v === 'object') {
    const o = v as { text?: unknown; result?: unknown; richText?: { text: string }[] };
    if (o.richText) return o.richText.map((x) => x.text).join('').trim();
    if (o.text != null) return String(o.text).trim();
    if (o.result != null) return String(o.result).trim();
  }
  return String(v).trim();
}

/** يقرأ الملف ويتحقق من شكله فقط؛ القواعد كلها في الخادم */
export async function parseResultsWorkbook(
  file: File,
  t: Pick<ResultsTemplate, 'kind' | 'targetId' | 'columns' | 'penalties'>,
): Promise<{ rows: ParsedResultRow[]; sha256: string; issues: { row: number; message: string }[] } | { error: string }> {
  if (file.size > 5 * 1024 * 1024) return { error: 'الملف أكبر من 5 ميغابايت' };
  const ExcelJS = await excel();
  const wb = new ExcelJS.Workbook();
  const buffer = await file.arrayBuffer();
  try {
    await wb.xlsx.load(buffer);
  } catch {
    return { error: 'تعذّرت قراءة الملف: تأكد أنه ملف Excel (.xlsx) سليم' };
  }
  const meta = wb.getWorksheet(META);
  if (!meta || cellText(meta.getCell('A1').value) !== VERSION) return { error: 'الملف ليس من قالب النظام أو إصداره قديم: نزّل القالب من جديد' };
  if (cellText(meta.getCell('B1').value) !== t.kind || cellText(meta.getCell('C1').value) !== t.targetId)
    return { error: t.kind === 'exam_results' ? 'هذا القالب لاختبار آخر: نزّل قالب هذا الاختبار' : 'هذا القالب لدورة أخرى: نزّل قالب هذه الدورة' };
  const ws = wb.getWorksheet(DATA);
  if (!ws) return { error: `لا توجد ورقة «${DATA}»` };
  const head = headers(t);
  if (head.some((h, i) => cellText(ws.getRow(1).getCell(i + 1).value) !== h)) return { error: 'أعمدة القالب تغيّرت (أو تغيّرت بنود التقييم): نزّل القالب من جديد' };

  const rows: ParsedResultRow[] = [];
  const issues: { row: number; message: string }[] = [];
  const num = (s: string) => (s === '' ? null : Number(s));
  for (let r = 2; r <= ws.rowCount; r++) {
    const cells = head.map((_, i) => cellText(ws.getRow(r).getCell(i + 1).value));
    const id = cells[0]!;
    const data = cells.slice(2);
    if (!id || data.every((c) => !c)) continue;
    const values: Record<string, number | null> = {};
    let bad = false;
    t.columns.forEach((c, k) => {
      const v = num(data[k]!);
      if (v !== null && !Number.isFinite(v)) bad = true;
      values[c.key] = v;
    });
    if (bad) {
      issues.push({ row: r, message: 'درجة ليست رقماً' });
      continue;
    }
    const out: ParsedResultRow = { row: r, student_id: id, values };
    if (t.kind === 'exam_results') {
      if (Object.values(values).some((v) => v === null)) {
        issues.push({ row: r, message: 'أكمل درجات كل البنود لهذا الطالب أو اترك صفه فارغاً' });
        continue;
      }
      const m = num(data[t.columns.length] ?? '') ?? 0;
      const h = num(data[t.columns.length + 1] ?? '') ?? 0;
      if (!Number.isInteger(m) || !Number.isInteger(h) || m < 0 || h < 0) {
        issues.push({ row: r, message: 'الأخطاء والتنبيهات أعداد صحيحة' });
        continue;
      }
      out.mistakes = m;
      out.hesitations = h;
    }
    rows.push(out);
  }
  if (!rows.length && !issues.length) return { error: 'لا درجات في الملف' };
  return { rows, sha256: await sha256Hex(buffer), issues };
}
