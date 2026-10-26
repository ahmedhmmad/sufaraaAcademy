import { describe, expect, it } from 'vitest';
import { buildTemplate, parseWorkbook } from './xlsx';

async function fileFrom(wb: Awaited<ReturnType<typeof buildTemplate>>) {
  const buf = await wb.xlsx.writeBuffer();
  return new File([buf as BlobPart], 't.xlsx');
}

describe('قوالب Excel', () => {
  it('قالب الطلاب: يُقرأ بعد التعبئة، وتُتجاهل الصفوف الفارغة', async () => {
    const wb = await buildTemplate('student');
    const ws = wb.getWorksheet('البيانات')!;
    ws.getRow(2).values = ['أحمد خالد', 'ahmad.k23', 'ذكر', '2012-05-01'];
    ws.getRow(4).values = ['سارة علي', 'sara.a24', 'أنثى'];
    const res = await parseWorkbook(await fileFrom(wb), 'student');
    expect('rows' in res && res.rows.map((r) => [r.rowNumber, r.full_name, r.username, r.gender, r.birth_date])).toEqual([
      [2, 'أحمد خالد', 'ahmad.k23', 'ذكر', '2012-05-01'],
      [4, 'سارة علي', 'sara.a24', 'أنثى', ''],
    ]);
  });

  it('يرفض قالباً من النوع الآخر، وملفاً بلا meta، وأعمدة معدّلة، وملفاً فارغاً', async () => {
    const teacher = await buildTemplate('teacher');
    teacher.getWorksheet('البيانات')!.getRow(2).values = ['م', 'teach.one'];
    expect(await parseWorkbook(await fileFrom(teacher), 'student')).toHaveProperty('error');

    const noMeta = await buildTemplate('student');
    noMeta.removeWorksheet(noMeta.getWorksheet('meta')!.id);
    expect(await parseWorkbook(await fileFrom(noMeta), 'student')).toHaveProperty('error');

    const renamed = await buildTemplate('student');
    renamed.getWorksheet('البيانات')!.getCell('B1').value = 'user';
    expect(await parseWorkbook(await fileFrom(renamed), 'student')).toHaveProperty('error');

    expect(await parseWorkbook(await fileFrom(await buildTemplate('student')), 'student')).toEqual({ error: 'لا صفوف في الملف' });
    expect(await parseWorkbook(new File([new Uint8Array([1, 2, 3])], 'x.xlsx'), 'student')).toHaveProperty('error');
  });
});
