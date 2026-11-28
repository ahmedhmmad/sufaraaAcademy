import ExcelJS from 'exceljs';
import { describe, expect, it } from 'vitest';
import { BRAND, argb } from '@/lib/brand';
import { parsePurgeParams, purgeParamsError, purgeRpcArgs } from './purge';
import { buildPurgeWorkbook, purgeSheetCells } from './reports/purge-xlsx';

describe('D196: معاملات الحذف بين تاريخين', () => {
  const ok = { kinds: ['student_attendance' as const], from: '2026-01-01', to: '2026-02-28', center: null, circle: null };

  it('تقبل المدخلات السليمة', () => expect(purgeParamsError(ok)).toBeNull());
  it('ترفض بلا بنود أو ببند غير معروف (المالية ليست بنداً)', () => {
    expect(purgeParamsError({ ...ok, kinds: [] })).toBe('اختر بنداً واحداً على الأقل');
    expect(purgeParamsError({ ...ok, kinds: ['journal_entries' as never] })).toBe('بند غير معروف');
  });
  it('ترفض البداية بعد النهاية والمدة فوق سنة', () => {
    expect(purgeParamsError({ ...ok, from: '2026-03-01' })).toBe('تاريخ البداية بعد تاريخ النهاية');
    expect(purgeParamsError({ ...ok, from: '2025-01-01' })).toBe('المدة لا تتجاوز سنة واحدة');
  });
  it('تقرأ الجسم دون ثقة وتزيل التكرار', () => {
    const p = parsePurgeParams({ kinds: ['enrollments', 'enrollments', 5], from: ' 2026-01-01 ', to: '2026-01-31', center: '' });
    expect(p).toEqual({ kinds: ['enrollments'], from: '2026-01-01', to: '2026-01-31', center: null, circle: null });
    expect(purgeRpcArgs(p)).toEqual({ p_kinds: ['enrollments'], p_from: '2026-01-01', p_to: '2026-01-31', p_center: null, p_circle: null });
  });
});

describe('D196: نسخة Excel قبل الحذف', () => {
  const params = { kinds: ['student_attendance' as const, 'enrollments' as const], from: '2026-01-01', to: '2026-02-28', center: null, circle: null };
  const rows = {
    student_attendance: [{ date: '2026-02-10', student: 'أحمد', circle: 'حلقة', center: 'مركز', status: 'absent', note: null, entered_by: 'معلم', entered_at: '2026-02-10T16:05:00Z' }],
    enrollments: [{ student: 'أحمد', circle: 'حلقة', center: 'مركز', start_date: '2026-02-03', end_date: null, status: 'active', program: 'hifz' }],
  };

  it('الخلايا بالعربية والتاريخ بصيغة لا تنقلب', () => {
    expect(purgeSheetCells('student_attendance', rows.student_attendance)[0]).toEqual([1, '2026/02/10', 'أحمد', 'حلقة', 'مركز', 'غائب', '—', 'معلم', '2026/02/10 16:05']);
    expect(purgeSheetCells('enrollments', rows.enrollments)[0]).toEqual([1, 'أحمد', 'حلقة', 'مركز', '2026/02/03', '—', 'نشط', 'تحفيظ']);
  });

  it('ورقة لكل بند برأس ذهبي ونص كحلي وتظليل كحلي فاتح', async () => {
    const wb = buildPurgeWorkbook(params, { ...rows, student_attendance: [...rows.student_attendance, ...rows.student_attendance] }, { at: '2026-11-28T10:00:00Z' });
    expect(wb.worksheets.map((w) => w.name)).toEqual(['حضور الطلاب', 'سجلات التسجيل في الحلقات']);
    const ws = wb.worksheets[0]!;
    const head = ws.getCell('B4');
    expect(head.value).toBe('التاريخ');
    expect((head.fill as ExcelJS.FillPattern).fgColor?.argb).toBe(argb(BRAND.gold));
    expect(head.font?.color?.argb).toBe(argb(BRAND.navy));
    expect((ws.getCell('B6').fill as ExcelJS.FillPattern).fgColor?.argb).toBe(argb(BRAND.navyLight));
    const buf = await wb.xlsx.writeBuffer();
    expect(buf.byteLength).toBeGreaterThan(1000);
  });
});
