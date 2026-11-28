// Excel (.xlsx) و CSV ← جداول نص الكتاب (spec/85 §3.2): كل ورقة ظاهرة فيها بيانات جدول (أول صف رأسه)،
// والقيم كما تظهر في Excel (التاريخ والنسبة والأرقام بتنسيقها، ونتيجة المعادلة)، والصفوف والأعمدة الفارغة والمخفية تُحذف.
// ألوان الخلايا وخطوطها لا تُنقل: الجدول برأس ذهبي ونص كحلي (الهوية البصرية).
import ExcelJS from 'exceljs';
import { cleanText, IMPORT_LIMITS, ImportError, type ImportBlock, type ImportResult } from './types';
import { openZip } from './zip';

const pad2 = (n: number) => String(n).padStart(2, '0');

/** تنسيق Excel بلا النصوص الحرفية والألوان والأقسام الشرطية */
const bareFmt = (fmt: string) => fmt.split(';')[0]!.replace(/"[^"]*"|\[[^\]]*\]|\\./g, '');

/** تاريخ بصيغة 18/11/2026 (لا تنقلب في سطر عربي)، والوقت إن كان في التنسيق */
export function fmtDate(d: Date, fmt: string): string {
  const f = bareFmt(fmt).toLowerCase();
  const date = `${pad2(d.getUTCDate())}/${pad2(d.getUTCMonth() + 1)}/${d.getUTCFullYear()}`;
  const time = `${pad2(d.getUTCHours())}:${pad2(d.getUTCMinutes())}`;
  const hasDate = /[dy]/.test(f) || !/h/.test(f);
  const hasTime = /h/.test(f);
  return hasDate && hasTime ? `${date} ${time}` : hasTime ? time : date;
}

export function fmtNum(v: number, fmt: string | undefined): string {
  const f = bareFmt(fmt || 'General');
  if (!f || /^general$/i.test(f) || !/[0#?]/.test(f)) return String(Number(v.toPrecision(12)));
  const pct = f.includes('%');
  const decimals = /\.([0#?]+)/.exec(f)?.[1]?.length ?? 0;
  const n = pct ? v * 100 : v;
  const s = /[0#],[0#]/.test(f)
    ? n.toLocaleString('en-US', { minimumFractionDigits: decimals, maximumFractionDigits: decimals })
    : n.toFixed(decimals);
  return pct ? `${s}%` : s;
}

/** تنسيق تاريخ لا يعرفه exceljs (مخصص): رقم تسلسلي بتنسيق فيه يوم أو سنة أو ساعة */
const isDateFmt = (fmt: string | undefined) => !!fmt && /[dyh]/i.test(bareFmt(fmt)) && !/[0#]/.test(bareFmt(fmt));
const serialDate = (v: number) => new Date(Date.UTC(1899, 11, 30) + Math.round(v * 86400000));

export function cellText(cell: ExcelJS.Cell): string {
  if (cell.isMerged && cell.master.address !== cell.address) return '';
  let v: unknown = cell.value;
  if (v && typeof v === 'object' && !(v instanceof Date)) {
    const o = v as Record<string, unknown>;
    if ('richText' in o && Array.isArray(o.richText)) return (o.richText as { text: string }[]).map((t) => t.text).join('');
    if ('error' in o) return String(o.error);
    if ('formula' in o || 'sharedFormula' in o || 'result' in o) v = o.result;
    else if ('text' in o) {
      const t = o.text as unknown;
      return typeof t === 'object' && t && 'richText' in t ? (t as { richText: { text: string }[] }).richText.map((x) => x.text).join('') : String(t ?? '');
    }
    if (v && typeof v === 'object' && !(v instanceof Date)) return 'error' in (v as object) ? String((v as { error: unknown }).error) : '';
  }
  if (v === null || v === undefined) return '';
  if (v instanceof Date) return fmtDate(v, cell.numFmt ?? '');
  if (typeof v === 'number') return isDateFmt(cell.numFmt) ? fmtDate(serialDate(v), cell.numFmt!) : fmtNum(v, cell.numFmt);
  if (typeof v === 'boolean') return v ? 'نعم' : 'لا';
  return String(v);
}

/** يحذف الصفوف والأعمدة الفارغة تماماً */
export function trimGrid(grid: string[][]): string[][] {
  const rows = grid.filter((r) => r.some((c) => c));
  const width = Math.max(0, ...rows.map((r) => r.length));
  const keep = Array.from({ length: width }, (_, c) => rows.some((r) => r[c])).map((k, i) => (k ? i : -1)).filter((i) => i >= 0);
  return rows.map((r) => keep.map((i) => r[i] ?? ''));
}

export async function importXlsx(buf: Buffer): Promise<ImportResult> {
  await openZip(buf); // حد الحجم بعد فك الضغط قبل أن يقرأه exceljs كله
  const wb = new ExcelJS.Workbook();
  try {
    await wb.xlsx.load(buf as unknown as ArrayBuffer);
  } catch {
    throw new ImportError('ليس ملف Excel سليماً');
  }
  const warnings: string[] = [];
  const tables: { name: string; rows: string[][] }[] = [];
  wb.eachSheet((ws) => {
    if (ws.state && ws.state !== 'visible') return;
    const lastRow = ws.rowCount;
    const lastCol = Math.min(ws.columnCount, IMPORT_LIMITS.sheetCols);
    if (ws.columnCount > IMPORT_LIMITS.sheetCols) warnings.push(`الورقة «${ws.name}»: قُرئ أول ${IMPORT_LIMITS.sheetCols} عموداً`);
    const hiddenCols = new Set<number>();
    for (let c = 1; c <= lastCol; c++) if (ws.getColumn(c).hidden) hiddenCols.add(c);
    const grid: string[][] = [];
    for (let r = 1; r <= lastRow; r++) {
      const row = ws.getRow(r);
      if (row.hidden) continue;
      const out: string[] = [];
      for (let c = 1; c <= lastCol; c++) if (!hiddenCols.has(c)) out.push(cleanText(cellText(row.getCell(c))).trim());
      if (out.some((x) => x)) grid.push(out);
      if (grid.length > IMPORT_LIMITS.sheetRows) break;
    }
    if (grid.length > IMPORT_LIMITS.sheetRows) {
      grid.length = IMPORT_LIMITS.sheetRows;
      warnings.push(`الورقة «${ws.name}»: قُرئ أول ${IMPORT_LIMITS.sheetRows} صف`);
    }
    const rows = trimGrid(grid);
    if (rows.length) tables.push({ name: cleanText(ws.name).trim(), rows });
  });
  if (!tables.length) warnings.push('لا بيانات في أوراق الملف الظاهرة');
  const blocks: ImportBlock[] = tables.map((t) => ({ t: 'tbl', rows: t.rows, title: t.name, heading: tables.length > 1 }));
  return { kind: 'xlsx', blocks, images: [], warnings };
}

// ---------------------------------------------------------------- CSV

/** نص CSV: UTF-8 (بـBOM أو بدونه)، وإن لم يكن UTF-8 سليماً فترميز ويندوز العربي (1256) */
export function decodeCsv(buf: Buffer): string {
  const utf8 = new TextDecoder('utf-8').decode(buf).replace(/^﻿/, '');
  if (!utf8.includes('�')) return utf8;
  try {
    return new TextDecoder('windows-1256').decode(buf);
  } catch {
    return utf8;
  }
}

/** محلل CSV (RFC 4180): علامات اقتباس مزدوجة، والفاصل , أو ; أو Tab بحسب السطر الأول */
export function parseCsv(text: string): string[][] {
  const first = text.split(/\r?\n/, 1)[0] ?? '';
  const count = (ch: string) => first.split(ch).length - 1;
  const sep = [',', ';', '\t'].sort((a, b) => count(b) - count(a))[0]!;
  const rows: string[][] = [];
  let row: string[] = [];
  let cell = '';
  let q = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i]!;
    if (q) {
      if (ch === '"') {
        if (text[i + 1] === '"') {
          cell += '"';
          i++;
        } else q = false;
      } else cell += ch;
    } else if (ch === '"' && !cell) q = true;
    else if (ch === sep) {
      row.push(cell);
      cell = '';
    } else if (ch === '\n' || ch === '\r') {
      if (ch === '\r' && text[i + 1] === '\n') i++;
      row.push(cell);
      rows.push(row);
      row = [];
      cell = '';
    } else cell += ch;
  }
  if (cell || row.length) {
    row.push(cell);
    rows.push(row);
  }
  return rows;
}

export function importCsv(buf: Buffer): ImportResult {
  const grid = parseCsv(decodeCsv(buf))
    .slice(0, IMPORT_LIMITS.sheetRows + 1)
    .map((r) => r.slice(0, IMPORT_LIMITS.sheetCols).map((c) => cleanText(c).trim()));
  const warnings: string[] = [];
  if (grid.length > IMPORT_LIMITS.sheetRows) {
    grid.length = IMPORT_LIMITS.sheetRows;
    warnings.push(`قُرئ أول ${IMPORT_LIMITS.sheetRows} صف`);
  }
  const rows = trimGrid(grid);
  if (!rows.length) warnings.push('لا بيانات في الملف');
  return { kind: 'csv', blocks: rows.length ? [{ t: 'tbl', rows }] : [], images: [], warnings };
}
