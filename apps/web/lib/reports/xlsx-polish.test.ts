import ExcelJS from 'exceljs';
import { describe, expect, it } from 'vitest';
import { BRAND, argb } from '@/lib/brand';
import { HEADER_FONT, TABLE_FONT, headerLines, polishSheet, widthFor } from './xlsx-polish';

const EDGE = { style: 'thin' as const, color: { argb: argb(BRAND.navy) } };
const THIN = { top: EDGE, left: EDGE, bottom: EDGE, right: EDGE };

describe('تنسيق جداول Excel المصدَّرة', () => {
  it('الرأس والمحتوى عريضان بخط أكبر، وفي الوسط، وسطر واحد، والعرض يتسع للنص', () => {
    const wb = new ExcelJS.Workbook();
    const ws = wb.addWorksheet('t');
    ws.columns = [{ width: 4 }, { width: 10 }, { width: 5 }, { width: 5 }];
    ws.getCell('A1').value = 'عنوان خارج الجدول';
    const h = ws.getCell('B2');
    h.value = 'اسم الطالب/ـة رباعي';
    h.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: argb(BRAND.gold) } };
    h.border = THIN;
    h.font = { size: 10 };
    h.alignment = { wrapText: true };
    const b = ws.getCell('B3');
    b.value = 'عبد الرحمن محمد عبد الله أبو شمالة';
    b.border = THIN;
    b.alignment = { horizontal: 'right', wrapText: true };
    ws.mergeCells('C3:D3');
    ws.getCell('C3').value = 'من سورة البقرة آية 255';
    ws.getCell('C3').border = THIN;
    ws.getCell('D3').border = THIN;

    polishSheet(ws);

    expect(h.font).toMatchObject({ bold: true, size: HEADER_FONT });
    expect(b.font).toMatchObject({ bold: true, size: TABLE_FONT });
    expect(h.alignment).toMatchObject({ horizontal: 'center', vertical: 'middle', wrapText: true }); // الرأس على سطرين
    expect(b.alignment).toMatchObject({ horizontal: 'center', vertical: 'middle', wrapText: false }); // المحتوى سطر واحد
    expect(headerLines('تاريخ متوقع لنهاية الدورة')).toEqual(['تاريخ متوقع', 'لنهاية الدورة']);
    expect(headerLines('عدد\nالطلبة')).toEqual(['عدد', 'الطلبة']);
    expect(ws.getColumn(2).width).toBeGreaterThanOrEqual(widthFor(b.value as string, TABLE_FONT));
    expect((ws.getColumn(3).width ?? 0) + (ws.getColumn(4).width ?? 0)).toBeGreaterThanOrEqual(widthFor('من سورة البقرة آية 255', TABLE_FONT));
    expect(ws.getCell('A1').font?.bold).toBeFalsy(); // ما خارج الجدول لا يُمَس
    expect(ws.pageSetup.fitToWidth).toBe(1);
  });
});
