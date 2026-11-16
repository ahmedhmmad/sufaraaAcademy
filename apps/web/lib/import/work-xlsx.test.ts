import { describe, expect, it } from 'vitest';
import { buildWorkTemplate, parseWorkWorkbook } from './work-xlsx';

async function fileFrom(wb: Awaited<ReturnType<typeof buildWorkTemplate>>) {
  return new File([(await wb.xlsx.writeBuffer()) as BlobPart], 't.xlsx');
}

describe('قوالب استيراد الأعمال والحضور', () => {
  it('أعمال الطلاب: تُقرأ الصفوف المعبّأة وتُحسب بصمة الملف', async () => {
    const wb = await buildWorkTemplate('student_work');
    wb.getWorksheet('البيانات')!.getRow(2).values = ['ahmad.k23', 'حلقة الفاتحة', '2026-10-20', 'مراجعة', '2', 'جيد'];
    const res = await parseWorkWorkbook(await fileFrom(wb), 'student_work');
    expect('rows' in res).toBe(true);
    if ('rows' in res) {
      expect(res.rows).toEqual([{ rowNumber: 2, cells: ['ahmad.k23', 'حلقة الفاتحة', '2026-10-20', 'مراجعة', '2', 'جيد'] }]);
      expect(res.sha256).toMatch(/^[0-9a-f]{64}$/);
    }
  });

  it('يرفض نوع قالب مختلفاً، ومعدّل الأعمدة، والفارغ', async () => {
    const att = await buildWorkTemplate('teacher_attendance');
    att.getWorksheet('البيانات')!.getRow(2).values = ['t.one', '2026-10-20', 'حاضر'];
    expect(await parseWorkWorkbook(await fileFrom(att), 'student_work')).toHaveProperty('error');
    const renamed = await buildWorkTemplate('student_work');
    renamed.getWorksheet('البيانات')!.getCell('A1').value = 'x';
    expect(await parseWorkWorkbook(await fileFrom(renamed), 'student_work')).toHaveProperty('error');
    expect(await parseWorkWorkbook(await fileFrom(await buildWorkTemplate('student_work')), 'student_work')).toEqual({ error: 'لا صفوف في الملف' });
  });
});

describe('قالب ملخص التقرير الشهري (D108)', () => {
  it('يُقرأ صف الحلقة والشهر والدروس والعدد', async () => {
    const wb = await buildWorkTemplate('monthly_summary');
    wb.getWorksheet('البيانات')!.getRow(2).values = ['التأهيلية', '2026-04', 'الدروس 1 إلى 5', '6'];
    const res = await parseWorkWorkbook(await fileFrom(wb), 'monthly_summary');
    expect('rows' in res && res.rows).toEqual([{ rowNumber: 2, cells: ['التأهيلية', '2026-04', 'الدروس 1 إلى 5', '6'] }]);
    expect(await parseWorkWorkbook(await fileFrom(wb), 'student_work')).toHaveProperty('error');
  });
});
