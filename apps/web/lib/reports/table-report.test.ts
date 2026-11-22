import { describe, expect, it } from 'vitest';
import { BRAND, argb } from '@/lib/brand';
import { TABLE_FONT } from './xlsx-polish';
import { buildTableWorkbook, paginateReport, rate, type TableReport } from './table-report';

const report = (rows: number, total = true): TableReport => ({
  title: 'لوحة الأوائل',
  file: 'x',
  meta: [['الفترة', 'من 2026/11/01 إلى 2026/11/20']],
  sections: [
    { heading: 'الأكثر تثبيتاً', headers: ['الترتيب', 'الطالب/ـة', 'الصفحات'], rows: [[1, 'أحمد', 3.5]] },
    {
      heading: 'الترتيب الكامل',
      headers: ['م', 'الطالب/ـة', 'أيام\nالحضور', 'النقاط'],
      rows: Array.from({ length: rows }, (_, i) => [i + 1, `طالب ${i + 1}`, 4, 10]),
      total: total ? { label: 'المجموع', span: 2, values: [4 * rows, 10 * rows] } : undefined,
    },
  ],
});

describe('تصدير شاشات التقارير (D137)', () => {
  it('ملف Excel: العنوان والترويسة ثم لكل قسم عنوانه ورأس ذهبي وصفوف بتظليل متناوب ومجموع', () => {
    const ws = buildTableWorkbook(report(3)).worksheets[0]!;
    expect(ws.getCell('A1').value).toBe('لوحة الأوائل');
    const values = (r: number) => (ws.getRow(r).values as unknown[]).slice(1);
    const all = Array.from({ length: ws.rowCount }, (_, i) => values(i + 1));
    const headRow = all.findIndex((v) => v[0] === 'م') + 1;
    expect(headRow).toBeGreaterThan(0);
    const head = ws.getCell(headRow, 1);
    expect((head.fill as { fgColor: { argb: string } }).fgColor.argb).toBe(argb(BRAND.gold));
    expect(head.font).toMatchObject({ bold: true });
    expect(ws.getCell(headRow + 1, 2).value).toBe('طالب 1');
    expect(ws.getCell(headRow + 1, 2).font?.size).toBe(TABLE_FONT);
    expect((ws.getCell(headRow + 2, 1).fill as { fgColor: { argb: string } }).fgColor.argb).toBe(argb(BRAND.navyLight));
    expect(ws.getCell(headRow + 4, 1).value).toBe('المجموع');
    expect(ws.getCell(headRow + 4, 3).value).toBe(12);
    expect(all.some((v) => v[0] === 'الأكثر تثبيتاً')).toBe(true);
  });

  it('PDF: الصفحات لا تتجاوز سعتها، ورأس القسم يتكرر، والمجموع مع آخر صف، وكل صف مرة واحدة', () => {
    const pages = paginateReport(report(60), { first: 17, rest: 21 });
    expect(pages.length).toBeGreaterThan(2);
    const tables = pages.flat().filter((x) => x.kind === 'table');
    const seen = tables.filter((t) => t.kind === 'table' && t.section === 1).flatMap((t) => (t.kind === 'table' ? t.rows.map((r) => r.index) : []));
    expect(seen).toEqual(Array.from({ length: 60 }, (_, i) => i));
    const last = tables[tables.length - 1]!;
    expect(last.kind === 'table' && last.total && last.rows.length > 0).toBe(true);
    for (const [p, items] of pages.entries()) {
      const units = items.reduce((n, x) => n + (x.kind === 'heading' ? 1.5 : 2 + x.rows.length + (x.total || x.empty ? 1 : 0)), 0);
      expect(units).toBeLessThanOrEqual(p === 0 ? 17 : 21);
    }
    // عنوان القسم لا يبقى آخر عنصر في صفحة
    for (const items of pages) expect(items[items.length - 1]?.kind).toBe('table');
  });

  it('قسم بلا صفوف يظهر بنص «لا بيانات»، والنسبة لا تقسم على صفر', () => {
    const pages = paginateReport(report(0, false), { first: 17, rest: 21 });
    const t = pages.flat().filter((x) => x.kind === 'table')[1]!;
    expect(t.kind === 'table' && t.empty).toBe(true);
    expect(rate(3, 0)).toBe('—');
    expect(rate(9, 10)).toBe('90%');
  });

  it('كشف الحضور (D153): بالعرض دائماً، واسم اليوم كاملاً عمودياً لا يوسّع عموده', () => {
    const wb = buildTableWorkbook({
      title: 'سجل حضوري',
      file: 'x',
      meta: [],
      landscape: true,
      sections: [{ headers: ['م', 'المعلم/ـة', '1\nالأحد', '2\nالاثنين', 'حاضر'], verticalHeads: [2, 3], rows: [[1, 'أحمد', '✓', 'غ', 1]] }],
    });
    const ws = wb.worksheets[0]!;
    expect(ws.pageSetup.orientation).toBe('landscape');
    const head = ws.getRow(3);
    expect(head.getCell(3).value).toBe('1 الأحد');
    expect(head.getCell(3).alignment?.textRotation).toBe(90);
    expect(head.getCell(2).alignment?.textRotation).toBeUndefined();
    // العمود العمودي أضيق من عمود الاسم، والصف أطول من رأس عادي
    expect(ws.getColumn(4).width!).toBeLessThan(ws.getColumn(2).width!);
    expect(head.height).toBeGreaterThan(60);
  });
});
