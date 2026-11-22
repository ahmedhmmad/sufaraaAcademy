// تنسيق موحّد لجداول تقارير Excel المصدَّرة (طلب المالك 2026-11-20): خط أكبر وعريض، وتوسيط الرأس والمحتوى،
// والمحتوى بسطر واحد بلا التفاف، ورأس الجدول على سطرين متوازنين (فلا يوسّع رأسٌ طويل عموده)،
// وعروض أعمدة تتسع لأطول نص فلا تتداخل الأعمدة ولا يُقصّ النص.
// خلية الجدول = خلية لها حدود؛ ورأس الجدول = خلية بتعبئة ذهبية. ما سواها (العنوان وحقول الترويسة) لا يُمَس.
import type ExcelJS from 'exceljs';
import { BRAND, argb } from '@/lib/brand';

export const TABLE_FONT = 14;
export const HEADER_FONT = 14;
const MAX_WIDTH = 90;

const GOLD = argb(BRAND.gold).toUpperCase();

function text(v: ExcelJS.CellValue): string {
  if (v === null || v === undefined) return '';
  if (v instanceof Date) return '0000-00-00';
  if (typeof v === 'object') {
    if ('richText' in v) return v.richText.map((r) => r.text).join('');
    if ('result' in v) return text((v as ExcelJS.CellFormulaValue).result as ExcelJS.CellValue);
    if ('text' in v) return String((v as ExcelJS.CellHyperlinkValue).text);
    return '';
  }
  return String(v);
}

/** عرض العمود (بوحدات Excel) الذي يتسع للنص بخطه: الأطول سطراً إن وُجدت أسطر */
export function widthFor(s: string, size: number): number {
  const longest = Math.max(0, ...s.split('\n').map((l) => [...l].length));
  if (!longest) return 0;
  return Math.ceil(longest * (size / 11) * 1.4 + 3);
}

/** رأس على سطرين على الأكثر: السطور الصريحة (\n) كما هي، وإلا يُقسم عند أقرب مسافة لمنتصفه */
export function headerLines(s: string): string[] {
  if (s.includes('\n')) return s.split('\n');
  const words = s.split(' ');
  if (words.length < 2) return [s];
  let best: string[] = [s];
  let bestLen = Infinity;
  for (let i = 1; i < words.length; i++) {
    const a = words.slice(0, i).join(' ');
    const b = words.slice(i).join(' ');
    const m = Math.max([...a].length, [...b].length);
    if (m < bestLen) { bestLen = m; best = [a, b]; }
  }
  return best;
}

function isHeader(cell: ExcelJS.Cell): boolean {
  const f = cell.fill as ExcelJS.FillPattern | undefined;
  return f?.type === 'pattern' && (f.fgColor?.argb ?? '').toUpperCase() === GOLD;
}

function hasBorder(cell: ExcelJS.Cell): boolean {
  const b = cell.border;
  return !!(b && (b.top || b.bottom || b.left || b.right));
}

function colIndex(ref: string): number {
  const letters = ref.replace(/[0-9$]/g, '');
  let n = 0;
  for (const ch of letters) n = n * 26 + (ch.charCodeAt(0) - 64);
  return n;
}

export function polishSheet(ws: ExcelJS.Worksheet) {
  const merges: { top: number; left: number; bottom: number; right: number }[] = ((ws.model as { merges?: string[] }).merges ?? []).map((m) => {
    const [a, b] = m.split(':') as [string, string];
    return { top: Number(a.replace(/\D/g, '')), left: colIndex(a), bottom: Number(b.replace(/\D/g, '')), right: colIndex(b) };
  });
  const need = new Map<number, number>(); // عمود → أقل عرض
  const spanNeeds: { left: number; right: number; width: number }[] = [];
  const rowSize = new Map<number, number>();
  const rowLines = new Map<number, number>();
  const rowTall = new Map<number, number>();

  ws.eachRow({ includeEmpty: false }, (row, r) => {
    row.eachCell({ includeEmpty: true }, (cell, c) => {
      if (!hasBorder(cell)) return;
      const head = isHeader(cell);
      const size = Math.max(Number(cell.font?.size ?? 11), head ? HEADER_FONT : TABLE_FONT);
      cell.font = { ...cell.font, bold: true, size };
      cell.alignment = { ...cell.alignment, horizontal: 'center', vertical: 'middle', wrapText: head, shrinkToFit: false, readingOrder: 'rtl' };
      rowSize.set(r, Math.max(rowSize.get(r) ?? 0, size));
      const m = merges.find((x) => r >= x.top && r <= x.bottom && c >= x.left && c <= x.right);
      if (m && (m.top !== r || m.left !== c)) return; // خلية تابعة في دمج: قيمتها في خلية البداية
      const raw = text(cell.value);
      // رأس عمودي (أيام الشهر، D153): لا يوسّع عموده، ويرفع ارتفاع الصف بطول نصه
      if (head && cell.alignment?.textRotation) {
        rowTall.set(r, Math.max(rowTall.get(r) ?? 0, Math.ceil([...raw].length * size * 0.62 + 12)));
        need.set(c, Math.max(need.get(c) ?? 0, widthFor('00', size)));
        return;
      }
      const parts = head ? headerLines(raw) : [raw];
      if (!m || m.top === m.bottom) rowLines.set(r, Math.max(rowLines.get(r) ?? 1, parts.length));
      // الرأس يلتف داخل عموده (Excel)، والعرض لسطرين متوازنين مع هامش فلا ينزل لسطر ثالث
      const w = widthFor(parts.join('\n'), size) + (head && parts.length > 1 ? 2 : 0);
      if (m && m.right > m.left) spanNeeds.push({ left: m.left, right: m.right, width: w });
      else need.set(c, Math.max(need.get(c) ?? 0, w));
    });
  });

  for (const [c, w] of need) {
    const col = ws.getColumn(c);
    col.width = Math.min(MAX_WIDTH, Math.max(col.width ?? 8.43, w));
  }
  // النص المدموج على أعمدة: إن ضاق مجموعها عنه يُوسَّع آخرها بالفرق
  for (const s of spanNeeds) {
    let sum = 0;
    for (let c = s.left; c <= s.right; c++) sum += ws.getColumn(c).width ?? 8.43;
    if (sum < s.width) {
      const col = ws.getColumn(s.right);
      col.width = Math.min(MAX_WIDTH, (col.width ?? 8.43) + (s.width - sum));
    }
  }
  // ارتفاع الصف لسطر واحد، أو لسطرين في الرأس (الرأس المكوَّن من صفين يبقى صفين)
  for (const [r, size] of rowSize) ws.getRow(r).height = Math.max(rowTall.get(r) ?? 0, Math.round(size * (1.9 + ((rowLines.get(r) ?? 1) - 1) * 1.4) + 4));

  // الطباعة: الجدول كله بعرض الصفحة مهما اتسعت الأعمدة
  ws.pageSetup = { ...ws.pageSetup, fitToPage: true, fitToWidth: 1, fitToHeight: 0, horizontalCentered: true };
}

export function polishWorkbook<T extends ExcelJS.Workbook>(wb: T): T {
  wb.eachSheet((ws) => polishSheet(ws));
  return wb;
}
