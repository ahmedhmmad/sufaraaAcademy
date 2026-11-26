import { existsSync } from 'node:fs';
import { resolve } from 'node:path';
import ExcelJS from 'exceljs';
import { describe, expect, it } from 'vitest';
import { detectColumns, parseCourses, parseDate, parseNationalId, parsePhone, parseStudentsForm, planToQuarters, resolveCenter, usernameFor } from './students-form';

const CENTERS = [
  { id: 'c-abu', name: 'مركز أبو الدرداء' },
  { id: 'c-um', name: 'مركز أم الدرداء' },
  { id: 'c-fat', name: 'مركز فاطمة الزهراء أم الدرداء' },
  { id: 'c-rk', name: 'مدرسة الركيزة الثالثة' },
  { id: 'c-10', name: 'مركز العاشر من رمضان' },
  { id: 'c-on', name: 'مقرأة سفراء القرآن الالكترونية' },
];
const HEAD = ['طابع زمني', 'المركز', 'اسم الطالب/ـة رباعي', 'تاريخ الميلاد', 'رقم هوية الطالب/ـة', 'رقم الواتساب يبدأ ب00', 'الجنس', 'برنامج الطالب/ـة', 'نظام التسميع', 'عدد الأجزاء التي يحفظها الطالب/ـة:', 'خطة الطالب/ـة الشهرية \n(طالب التحفيظ ...)', 'الدورات الحاصل عليها الطالب/ـة', 'تاريخ التحاق الطالب/ـة بالحلقة', 'اسم المحفظ/ـة'];
const d = (s: string) => new Date(`${s}T00:00:00Z`);
const TODAY = new Date('2026-11-26T00:00:00Z');

describe('الأعمدة', () => {
  it('تُكتشف بالعناوين لا بالمواضع', () => {
    const shuffled = [...HEAD].reverse();
    const { map, missing } = detectColumns(shuffled);
    expect(missing).toEqual([]);
    expect(map.name).toBe(shuffled.indexOf(HEAD[2]!));
    expect(map.teacher).toBe(shuffled.indexOf(HEAD[13]!));
  });
  it('ملف معلمين أو ببنية خاطئة يُرفض بسبب واضح', () => {
    const r = parseStudentsForm([['تصنيف', 'اسم المركز', 'اسم الحلقة', 'اسم المحفظ/ـة رباعي'], ['x', 'y', 'z', 'w']], CENTERS);
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.error).toContain('اسم الطالب');
  });
});

describe('القيم', () => {
  it('الهوية: 9 أو 14 رقماً، الصفر الأول يبقى للنص، والفاسد مرفوض بسبب', () => {
    expect(parseNationalId('012345678').value).toBe('012345678');
    expect(parseNationalId(439090119).value).toBe('439090119');
    expect(parseNationalId('٤٣٩٠٩٠١١٩').value).toBe('439090119');
    expect(parseNationalId(29902090400323).value).toBe('29902090400323');
    expect(parseNationalId('444').error).toBeTruthy();
    expect(parseNationalId('لااحفظها').error).toContain('ليس رقماً');
    expect(parseNationalId(35807434).error).toContain('صفر');
    expect(parseNationalId('').value).toBeNull();
  });
  it('الجوال إلى +E.164 بما فيه المصري المبتور والمخفي الاتجاه', () => {
    expect(parsePhone('00592855182').value).toBe('+592855182');
    expect(parsePhone('+970 599108812').value).toBe('+970599108812');
    expect(parsePhone('01060326317').value).toBe('+201060326317');
    expect(parsePhone('1147980521').value).toBe('+201147980521');
    expect(parsePhone('‏‪01090897291‬‏').value).toBe('+201090897291');
    expect(parsePhone('972').error).toBeTruthy();
  });
  it('التاريخ: Date وISO وصيغة غير غامضة، ويرفض المستقبل والسنة الفاسدة والغامض', () => {
    expect(parseDate(d('2018-01-03'), TODAY).value).toBe('2018-01-03');
    expect(parseDate('2018-1-3', TODAY).value).toBe('2018-01-03');
    expect(parseDate('1/27/2020', TODAY).value).toBe('2020-01-27');
    expect(parseDate('5/1/0006', TODAY).error).toBeTruthy();
    expect(parseDate('1/27/1085', TODAY).error).toBeTruthy();
    expect(parseDate('3/4/2020', TODAY).error).toContain('غامض');
    expect(parseDate(d('2027-01-15'), TODAY).error).toContain('المستقبل');
  });
  it('مركزان بالاسم نفسه يفرّق بينهما قيد (بنين/بنات)', () => {
    const two = [...CENTERS, { id: 'c-fat-m', name: 'مركز فاطمة الزهراء أم الدرداء (بنين)' }];
    const id = (l: string) => (resolveCenter(l, two) as { id: string } | null)?.id;
    expect(id('مركز فاطمة أم الدرداء (بنين)')).toBe('c-fat-m');
    expect(id('مركز فاطمة أم الدرداء (بنات)')).toBe('c-fat');
  });
  it('الدورات والخطة', () => {
    expect(parseCourses('دورة القراءة العربية, دورة تأهيلية, أخرى')).toEqual({ ahkam: ['arabic_reading', 'qualifying'], other: true, unknown: [] });
    expect(parseCourses('سند, شيء غريب').unknown).toEqual(['شيء غريب']);
    expect(planToQuarters(20, 'hifz').value).toBe(80);
    expect(planToQuarters(2, 'tathbeet').value).toBe(160);
    expect(planToQuarters(50, 'tathbeet').error).toBeTruthy();
    expect(planToQuarters(160, 'hifz').value).toBe(640);
    expect(planToQuarters('00', 'hifz').value).toBe(0);
  });
  it('المركز: تطبيع الصيغ، (بنات/بنين)، والتام أولى من الاحتواء', () => {
    const id = (l: string) => (resolveCenter(l, CENTERS) as { id: string } | null)?.id;
    expect(id('مركز أبو الدرداء')).toBe('c-abu');
    expect(id('مركز أم الدرداء')).toBe('c-um');
    expect(id('مركز فاطمة أم الدرداء (بنات)')).toBe('c-fat');
    expect(id('مركز فاطمة أم الدرداء (بنين)')).toBe('c-fat');
    expect(id('مركز الركيزة الثالثة')).toBe('c-rk');
    expect(id('مقرأة سفراء القرآن الالكترونية')).toBe('c-on');
    expect(id('مركز مجهول')).toBeUndefined();
  });
});

const row = (o: Partial<Record<number, unknown>>) => {
  const r: unknown[] = new Array(14).fill(null);
  for (const [k, v] of Object.entries(o)) r[+k] = v;
  return r;
};

describe('الصفوف والدمج', () => {
  it('صف صالح، وصف بلا مركز معروف مرفوض، وفاسد الحقل يُستورد بتنبيه', () => {
    const r = parseStudentsForm(
      [
        HEAD,
        row({ 0: d('2026-10-30'), 1: 'مركز أبو الدرداء', 2: 'ريما سالم', 3: d('2018-01-03'), 4: 439090119, 5: '00592855182', 6: 'أنثى', 7: 'تحفيظ', 8: 'وجاهي', 9: 1, 10: 1, 11: 'أخرى', 12: d('2026-06-06'), 13: 'إيمان' }),
        row({ 1: 'مركز غامض', 2: 'اسم ما' }),
        row({ 1: 'مركز أم الدرداء', 2: 'علي', 4: '444', 3: d('2027-01-01') }),
      ],
      CENTERS,
      TODAY,
    );
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(r.data.rows).toHaveLength(2);
    expect(r.data.errors).toHaveLength(1);
    expect(r.data.errors[0]).toMatchObject({ row: 3, column: 'المركز' });
    const [a, b] = r.data.rows;
    expect(a).toMatchObject({ center_id: 'c-abu', national_id: '439090119', whatsapp: '+592855182', gender: 'f', delivery_mode: 'in_person', program_code: 'hifz', plan_quarters: 4, other_courses: true, joined_at: '2026-06-06' });
    expect(b).toMatchObject({ national_id: null, birth_date: null });
    expect(b!.warnings.length).toBe(2);
    expect(usernameFor(a!)).toBe('439090119');
    expect(usernameFor(b!)).toBeNull();
  });
  it('المكرر داخل الملف يُدمج: الأحدث يحسم ويكمله الأقدم، والمختلف الميلاد شخص آخر', () => {
    const r = parseStudentsForm(
      [
        HEAD,
        row({ 0: d('2026-10-30'), 1: 'مركز أم الدرداء', 2: 'سمية صلاح', 3: d('2010-01-01'), 5: '0599111111', 7: 'تحفيظ', 13: 'أ' }),
        row({ 0: d('2026-11-02'), 1: 'مركز أم الدرداء', 2: 'سميه  صلاح', 3: d('2010-01-01'), 6: 'أنثى', 7: 'تثبيت', 13: 'ب' }),
        row({ 0: d('2026-11-03'), 1: 'مركز أم الدرداء', 2: 'سمية صلاح', 3: d('2012-01-01') }),
      ],
      CENTERS,
      TODAY,
    );
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(r.data.rows).toHaveLength(2);
    const m = r.data.rows.find((x) => x.birth_date === '2010-01-01')!;
    expect(m.source_rows).toEqual([2, 3]);
    expect(m.program_label).toBe('تثبيت'); // الأحدث
    expect(m.whatsapp).toBe('+970599111111'); // أكمله الأقدم
    expect(m.gender).toBe('f');
    expect(r.data.merged[0]).toMatchObject({ kept: 3, dropped: [2] });
    expect(r.data.totalRows).toBe(3);
  });
  it('هوية واحدة لطالبين مختلفين لا تُحفظ لأيٍّ منهما', () => {
    const r = parseStudentsForm(
      [HEAD, row({ 1: 'مركز أم الدرداء', 2: 'أخ أول', 3: d('2010-01-01'), 4: 26908212101664 }), row({ 1: 'مركز أم الدرداء', 2: 'أخ ثان', 3: d('2012-01-01'), 4: 26908212101664 })],
      CENTERS,
      TODAY,
    );
    if (!r.ok) throw new Error('x');
    expect(r.data.rows.map((x) => x.national_id)).toEqual([null, null]);
    expect(r.data.rows[0]!.warnings.join()).toContain('مكرر لطلاب مختلفين');
  });
});

const FILE = resolve(__dirname, '../../../../Data/students.xlsx');
describe.skipIf(!existsSync(FILE))('الملف الحقيقي students.xlsx', () => {
  it('كل صف إما مستورد أو مرفوض بسبب أو مدموج: لا صف يضيع', async () => {
    const wb = new ExcelJS.Workbook();
    await wb.xlsx.readFile(FILE);
    const ws = wb.worksheets[0]!;
    const grid: unknown[][] = [];
    ws.eachRow({ includeEmpty: true }, (r, n) => {
      const cells: unknown[] = [];
      for (let c = 1; c <= ws.columnCount; c++) cells.push(r.getCell(c).value);
      grid[n - 1] = cells;
    });
    const r = parseStudentsForm(grid, CENTERS, TODAY);
    if (!r.ok) throw new Error(r.error);
    const dropped = r.data.merged.reduce((n, m) => n + m.dropped.length, 0);
    expect(r.data.totalRows).toBe(340);
    expect(r.data.rows.length + r.data.errors.length + dropped).toBe(340);
    expect(r.data.errors).toHaveLength(0);
    // لا هوية مكررة بين صفوف مختلفة بعد المعالجة
    const ids = r.data.rows.map((x) => x.national_id).filter(Boolean);
    expect(new Set(ids).size).toBe(ids.length);
  });
});
