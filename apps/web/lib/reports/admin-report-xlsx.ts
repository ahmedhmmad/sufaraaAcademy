// Excel للتقرير الإداري الشهري والسنوي (spec/128 ق-5): جداول الأرقام على نموذج «حصر إنجازات المراكز» بهوية الأكاديمية،
// ورقة لكل جدول ظاهر في التقرير، بالقيم النهائية.
import ExcelJS from 'exceljs';
import { BRAND, argb } from '@/lib/brand';
import { COURSE_TYPES, kindTables, metricLabel, periodLabel, reportTitle, type CenterRow, type Values, type WeeklyReport } from './weekly-admin';
import { polishWorkbook } from './xlsx-polish';

const SHEET: Record<string, string> = { 'hifz:attendance': 'التحفيظ', 'hifz:extra': 'السرد والفعاليات', 'course:types': 'الدورات', 'course:attendance': 'حضور الدورات' };

export function buildAdminReportWorkbook(r: WeeklyReport): ExcelJS.Workbook {
  const navy = { argb: argb(BRAND.navy) };
  const edge = { style: 'thin' as const, color: navy };
  const border: Partial<ExcelJS.Borders> = { top: edge, left: edge, bottom: edge, right: edge };
  const center: Partial<ExcelJS.Alignment> = { horizontal: 'center', vertical: 'middle', wrapText: true, readingOrder: 'rtl' };
  const fill = (c: string): ExcelJS.Fill => ({ type: 'pattern', pattern: 'solid', fgColor: { argb: argb(c) } });
  const wb = new ExcelJS.Workbook();

  for (const t of kindTables(r)) {
    const rows = t.rows.filter((x) => !x.hidden);
    for (const v of t.views.filter((x) => !x.hidden && rows.length)) {
      const types = v.key === 'types';
      const cols = 2 + v.metrics.length + v.computed.length;
      const ws = wb.addWorksheet(SHEET[`${t.kind}:${v.key}`]!, { views: [{ rightToLeft: true }], pageSetup: { paperSize: 9, orientation: 'landscape', fitToPage: true, fitToWidth: 1, fitToHeight: 0 } });
      const line = (n: number, text: string, size: number) => {
        ws.mergeCells(n, 1, n, cols);
        const c = ws.getCell(n, 1);
        c.value = text;
        c.font = { bold: true, size, color: navy };
        c.alignment = center;
        ws.getRow(n).height = size * 2;
      };
      line(1, `${reportTitle(r)}${r.status === 'draft' ? ' (مسودة)' : ''}`, 16);
      line(2, `${v.title}، ${periodLabel(r.period_type, r.week_start, r.week_end)}`, 13);

      const head = (row: number, col: number, text: string, toRow = row, toCol = col) => {
        if (toRow > row || toCol > col) ws.mergeCells(row, col, toRow, toCol);
        for (let y = row; y <= toRow; y++) for (let x = col; x <= toCol; x++) {
          const c = ws.getCell(y, x);
          c.font = { bold: true, size: 12, color: navy };
          c.fill = fill(BRAND.gold);
          c.alignment = center;
          c.border = border;
        }
        ws.getCell(row, col).value = text;
      };
      const last = types ? 5 : 4;
      head(4, 1, 'م', last);
      head(4, 2, 'المركز', last);
      v.metrics.forEach((m, i) => {
        const type = COURSE_TYPES.find((x) => m === `c_${x.key}`);
        if (types && type) {
          head(4, 3 + i, type.label, 4, 4 + i);
          head(5, 3 + i, 'العدد');
          head(5, 4 + i, type.done);
        } else if (!types || !m.startsWith('g_')) head(4, 3 + i, metricLabel(m, t.kind, r.period_type), last);
      });
      v.computed.forEach((c, i) => head(4, 3 + v.metrics.length + i, c.label, last));

      const write = (n: number, first: (string | number)[], values: Values, bg: string | null) => {
        const computed = v.computed.map((c) => { const s = c.get(values); return /^\d+$/.test(s) ? Number(s) : s; });
        [...first, ...v.metrics.map((m) => values[m] ?? '—'), ...computed].forEach((x, i) => {
          const c = ws.getCell(n, i + 1);
          c.value = x;
          c.font = { bold: true, color: navy };
          c.alignment = center;
          c.border = border;
          if (bg) c.fill = fill(bg);
        });
      };
      rows.forEach((row: CenterRow, i) => write(last + 1 + i, [i + 1, row.center], row.values, i % 2 ? BRAND.navyLight : null));
      write(last + 1 + rows.length, ['', 'المجموع'], t.total, BRAND.goldSoft);
      ws.views = [{ rightToLeft: true, state: 'frozen', xSplit: 2, ySplit: last }];
    }
  }
  if (!wb.worksheets.length) wb.addWorksheet('التقرير', { views: [{ rightToLeft: true }] }).getCell('A1').value = 'كل الجداول مخفية من التقرير';
  return polishWorkbook(wb);
}
