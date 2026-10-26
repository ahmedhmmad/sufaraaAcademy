// قراءة قوالب Excel وكتابتها في المتصفح (exceljs). الملف لا يغادر جهاز المستخدم قبل التحقق.
import type { ImportKind, RawRow } from './rows';
import { MAX_ROWS, TEMPLATE_VERSION } from './rows';

const DATA = 'البيانات';
const HELP = 'تعليمات';
const META = 'meta';
const COLS: Record<ImportKind, string[]> = {
  student: ['الاسم الكامل', 'اسم المستخدم', 'الجنس', 'تاريخ الميلاد'],
  teacher: ['الاسم الكامل', 'اسم المستخدم', 'الجنس', 'تاريخ الميلاد', 'البريد'],
};

async function excel() {
  return (await import('exceljs')).default;
}

function download(buffer: ArrayBuffer | Uint8Array, filename: string) {
  const blob = new Blob([buffer as BlobPart], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = filename;
  a.click();
  URL.revokeObjectURL(url);
}

export async function buildTemplate(kind: ImportKind) {
  const ExcelJS = await excel();
  const wb = new ExcelJS.Workbook();
  const ws = wb.addWorksheet(DATA, { views: [{ rightToLeft: true }] });
  ws.addRow(COLS[kind]).font = { bold: true };
  ws.columns = COLS[kind].map((header) => ({ header, width: header === 'الاسم الكامل' ? 30 : 20 }));
  ws.getRow(1).values = COLS[kind];
  for (let r = 2; r <= MAX_ROWS + 1; r++) {
    ws.getCell(`C${r}`).dataValidation = { type: 'list', allowBlank: true, formulae: ['"ذكر,أنثى"'] };
    ws.getCell(`D${r}`).numFmt = '@'; // نص: يمنع تحويل التاريخ إلى رقم
  }
  const help = wb.addWorksheet(HELP, { views: [{ rightToLeft: true }] });
  [
    ['تعليمات التعبئة'],
    [`ابدأ من الصف 2 في ورقة «${DATA}»، بحد أقصى ${MAX_ROWS} صف.`],
    ['اسم المستخدم: حروف لاتينية صغيرة وأرقام ونقطة وشرطة سفلية، من 4 إلى 30 حرفاً، ولا يتكرر.'],
    ['الجنس: اختر «ذكر» أو «أنثى» (اختياري). تاريخ الميلاد: YYYY-MM-DD (اختياري).'],
    kind === 'teacher' ? ['البريد اختياري للمعلم. كلمات المرور المؤقتة تُولَّد عند الاستيراد وتظهر مرة واحدة.'] : ['كلمات المرور المؤقتة تُولَّد عند الاستيراد وتظهر مرة واحدة.'],
    ['لا تغيّر أسماء الأعمدة ولا تحذف ورقة «meta».'],
  ].forEach((r) => help.addRow(r));
  help.getColumn(1).width = 90;
  const meta = wb.addWorksheet(META);
  meta.addRow([TEMPLATE_VERSION, kind]);
  meta.state = 'hidden';
  return wb;
}

export async function downloadTemplate(kind: ImportKind) {
  const wb = await buildTemplate(kind);
  download(await wb.xlsx.writeBuffer(), kind === 'student' ? 'قالب-الطلاب.xlsx' : 'قالب-المعلمين.xlsx');
}

function cellText(v: unknown): string {
  if (v == null) return '';
  if (v instanceof Date) return v.toISOString().slice(0, 10);
  if (typeof v === 'object') {
    const o = v as { text?: unknown; result?: unknown; richText?: { text: string }[] };
    if (o.richText) return o.richText.map((t) => t.text).join('').trim();
    if (o.text != null) return String(o.text).trim();
    if (o.result != null) return String(o.result).trim();
  }
  return String(v).trim();
}

export async function parseWorkbook(file: File, kind: ImportKind): Promise<{ rows: RawRow[] } | { error: string }> {
  if (file.size > 5 * 1024 * 1024) return { error: 'الملف أكبر من 5 ميغابايت' };
  const ExcelJS = await excel();
  const wb = new ExcelJS.Workbook();
  try {
    await wb.xlsx.load(await file.arrayBuffer());
  } catch {
    return { error: 'تعذّرت قراءة الملف: تأكد أنه ملف Excel (.xlsx) سليم' };
  }
  const meta = wb.getWorksheet(META);
  if (!meta || cellText(meta.getCell('A1').value) !== TEMPLATE_VERSION) return { error: 'الملف ليس من قالب النظام أو إصداره قديم: نزّل القالب من جديد' };
  if (cellText(meta.getCell('B1').value) !== kind) return { error: kind === 'student' ? 'هذا قالب المعلمين، اخترت استيراد الطلاب' : 'هذا قالب الطلاب، اخترت استيراد المعلمين' };
  const ws = wb.getWorksheet(DATA);
  if (!ws) return { error: `لا توجد ورقة «${DATA}»` };
  const header = COLS[kind].map((_, i) => cellText(ws.getRow(1).getCell(i + 1).value));
  if (header.join('|') !== COLS[kind].join('|')) return { error: 'أسماء الأعمدة تغيّرت: استخدم القالب كما نُزِّل' };

  const rows: RawRow[] = [];
  for (let r = 2; r <= ws.rowCount; r++) {
    const row = ws.getRow(r);
    const get = (c: number) => cellText(row.getCell(c).value);
    const raw: RawRow = { rowNumber: r, full_name: get(1), username: get(2), gender: get(3), birth_date: get(4), email: kind === 'teacher' ? get(5) : '' };
    if (!raw.full_name && !raw.username && !raw.gender && !raw.birth_date && !raw.email) continue;
    rows.push(raw);
  }
  if (!rows.length) return { error: 'لا صفوف في الملف' };
  if (rows.length > MAX_ROWS) return { error: `الحد الأقصى ${MAX_ROWS} صف في الملف الواحد` };
  return { rows };
}

export async function downloadResults(kind: ImportKind, results: { rowNumber: number; username: string; status: string; password?: string }[]) {
  const ExcelJS = await excel();
  const wb = new ExcelJS.Workbook();
  const ws = wb.addWorksheet('النتائج', { views: [{ rightToLeft: true }] });
  ws.addRow(['الصف', 'اسم المستخدم', 'النتيجة', 'كلمة المرور المؤقتة']).font = { bold: true };
  for (const r of results) ws.addRow([r.rowNumber, r.username, r.status, r.password ?? '']);
  ws.columns.forEach((c) => (c.width = 24));
  download(await wb.xlsx.writeBuffer(), kind === 'student' ? 'نتائج-استيراد-الطلاب.xlsx' : 'نتائج-استيراد-المعلمين.xlsx');
}
