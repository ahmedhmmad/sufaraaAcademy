// ملف مصطنع ببنية نموذج تقرير شهر المعلم (الترويسة صورة في 1–5، ثم تسميات مدموجة، ورأس بصفين، وصفوف فارغة مرقّمة).
// أسماء وهمية: ملفات المعلمين الحقيقية فيها أسماء طلاب فلا تدخل المستودع (spec/91 §7).
import ExcelJS from 'exceljs';
import { describe, expect, it } from 'vitest';
import {
  buildPreview, gridFromWorksheet, interpretRow, matchStudent, parseAmount, parseEnd, parseGrid, programOf, resolveSurah,
  type ParsedSheet, type RawRow, type RosterStudent,
} from './teacher-month-sheet';

async function sampleSheet(rows: (string | number | null)[][]): Promise<ParsedSheet> {
  const wb = new ExcelJS.Workbook();
  const ws = wb.addWorksheet('ورقة1');
  ws.getCell('A6').value = 'اسم المحفظ/ـة : معلم تجريبي أول';
  ws.getCell('G6').value = '  أيام الغياب : 1';
  ws.getCell('A7').value = 'رقم الواتس : 0590000000';
  ws.getCell('G7').value = ' عدد أيام الدوام : 21';
  ws.getCell('A8').value = 'وقت التحفيظ : بعد العصر';
  ws.getCell('G8').value = ' اسم المركز :  مركز النور';
  for (const r of [6, 7, 8]) {
    ws.mergeCells(`A${r}:F${r}`);
    ws.mergeCells(`G${r}:N${r}`);
  }
  const top = ['م', 'اسم الطالب/ـة رباعي', 'برنامج الطالب\n(قراءة عربية-حفظ-تثبيت-تحسين تلاوة)', 'الحفظ الجديد', '', '', '', '', 'عدد صفحات المراجعة', 'عدد الأجزاء المحفوظة', '', 'عدد أيام الحضور', 'خطة شهر 12 \n(عدد صفحات مطلوبة \nمن الطالب)', 'ملاحظات'];
  top.forEach((v, i) => { if (v) ws.getRow(9).getCell(i + 1).value = v; });
  ws.getCell('D10').value = 'من السورة آية رقم';
  ws.getCell('F10').value = 'إلى السورة آية رقم';
  ws.getCell('H10').value = 'عدد الصفحات';
  for (const c of ['A', 'B', 'C', 'I', 'L', 'M', 'N']) ws.mergeCells(`${c}9:${c}10`);
  ws.mergeCells('J9:K10');
  ws.mergeCells('D9:H9');
  ws.mergeCells('D10:E10');
  ws.mergeCells('F10:G10');
  rows.forEach((cells, i) => {
    const r = 11 + i;
    const [no, name, program, from, to, pages, review, juz, att, plan, notes] = cells;
    const put = (col: string, v: string | number | null | undefined) => { if (v !== null && v !== undefined && v !== '') ws.getCell(`${col}${r}`).value = v; };
    put('A', no); put('B', name); put('C', program); put('D', from); put('F', to); put('H', pages); put('I', review); put('J', juz); put('L', att); put('M', plan); put('N', notes);
    ws.mergeCells(`D${r}:E${r}`);
    ws.mergeCells(`F${r}:G${r}`);
    ws.mergeCells(`J${r}:K${r}`);
  });
  const buf = await wb.xlsx.writeBuffer();
  const back = new ExcelJS.Workbook();
  await back.xlsx.load(buf);
  const p = parseGrid(gridFromWorksheet(back.worksheets[0] as never));
  if ('error' in p) throw new Error(p.error);
  return p;
}

const raw = (cells: Partial<RawRow['cells']>, row = 11): RawRow => ({
  row,
  cells: { no: '', name: 'طالب', program: 'حفظ', from: '', to: '', pages: '', review: '', juz: '', attendance: '', plan: '', notes: '', ...cells },
});

describe('قراءة نموذج تقرير الشهر كما هو (D225 م-1)', () => {
  it('الترويسة والأعمدة بنص رأسها، والخلايا المدموجة، وتجاهل الصفوف المرقّمة الفارغة', async () => {
    const p = await sampleSheet([
      [1, 'سالم تجريبي الأول (منتظم)', 'حفظ', 'الناس', 'البلد تمت', 11, 5, 0, 18, 0.5, ''],
      [2, 'فهد تجريبي الثاني (غير منتظم)', 'قراءة عربية', 'ص 6', 'ص 12', 7, '-', '', 4, 10, 'بدأ في 9-11'],
      [3, null, null, null, null, null, null, null, null, null, null],
    ]);
    expect(p.header).toEqual({ teacher: 'معلم تجريبي أول', phone: '0590000000', time: 'بعد العصر', center: 'مركز النور', working_days: 21, teacher_absence: 1, plan_month: 12 });
    expect(p.missing).toEqual([]);
    expect(p.rows.map((r) => r.row)).toEqual([11, 12]);
    expect(p.rows[0]!.cells).toMatchObject({ name: 'سالم تجريبي الأول (منتظم)', from: 'الناس', to: 'البلد تمت', pages: '11', review: '5', juz: '0', attendance: '18', plan: '0.5' });
    expect(p.rows[1]!.cells.notes).toBe('بدأ في 9-11');
  });

  it('ملف بلا عمود «اسم الطالب» يُرفض برسالة', () => {
    expect(parseGrid([['شيء'], ['آخر']])).toEqual({ error: expect.stringContaining('اسم الطالب') });
  });
});

describe('تفسير الخلايا', () => {
  it('السور: «ال عمران»، والإملاء المتقارب، و«تمت»، والآية خارج السورة', () => {
    expect(resolveSurah('ال عمران')?.surah.number).toBe(3);
    expect(resolveSurah('البقيرة')).toMatchObject({ surah: { number: 2 }, fuzzy: true });
    expect(resolveSurah('سورة كذا وكذا')).toBeNull();
    expect(parseEnd('الأنبياء تمت')).toMatchObject({ kind: 'quran', end: { surah: 21, ayah: 112, done: true } });
    expect(parseEnd('الناس  1')).toMatchObject({ kind: 'quran', end: { surah: 114, ayah: 1 } });
    expect(parseEnd('الفاتحة 9')).toEqual({ kind: 'error', message: expect.stringContaining('خارج سورة') });
    expect(parseEnd('-')).toBeNull();
  });

  it('صفحات الكتاب: «ص 6» و«صفحة14» و«صقحة 4» (يُصحَّح)', () => {
    expect(parseEnd('ص 6')).toEqual({ kind: 'page', page: 6, typo: false });
    expect(parseEnd('صفحة14')).toEqual({ kind: 'page', page: 14, typo: false });
    expect(parseEnd('صقحة 4')).toEqual({ kind: 'page', page: 4, typo: true });
  });

  it('المقادير: الكسور، و«-» صفر، والفارغ null، وغير الرقم خطأ', () => {
    expect(parseAmount('4.5', 604)).toEqual({ value: 4.5 });
    expect(parseAmount('٣', 604)).toEqual({ value: 3 });
    expect(parseAmount('-', 604)).toEqual({ value: 0 });
    expect(parseAmount('', 604)).toEqual({ value: null });
    expect(parseAmount('كثير', 604).error).toBeDefined();
    expect(parseAmount('40', 30).error).toBeDefined();
  });

  it('البرنامج: الأربعة، والمركّب', () => {
    expect(programOf('تثبيت').code).toBe('tathbeet');
    expect(programOf('قراءة عربية').code).toBe('arabic_reading');
    expect(programOf('حفظ').code).toBe('hifz');
    expect(programOf('تحسين تلاوة').code).toBe('tajweed_improvement');
    expect(programOf('حفظ وقراءة عربية')).toEqual({ code: null, composite: true });
  });

  it('النطاق التنازلي، والسورة بلا آية في الطرفين، والحالة من القوسين', () => {
    const v = interpretRow(raw({ name: 'سالم تجريبي (منتظم)', from: 'الناس', to: 'الشرح', pages: '10' }), 22);
    expect(v.name).toBe('سالم تجريبي');
    expect(v.status).toBe('منتظم');
    expect(v.range).toEqual({ kind: 'quran', descending: true, from: { surah: 114, name: 'الناس', ayah: 1, done: false }, to: { surah: 94, name: 'الشرح', ayah: 8, done: true } });
    expect(v.issues.map((i) => i.level)).toEqual(['warn', 'warn']);
  });

  it('أخطاء تُعرض للتصحيح: برنامج مركّب، وحفظ بنطاق صفحات، وطرف فارغ، وحضور يزيد على الدوام، وملاحظة فيها حدث', () => {
    expect(interpretRow(raw({ program: 'حفظ وقراءة عربية', from: 'صفحة 4', to: 'صفحة 12' }), 21).issues.some((i) => i.level === 'error' && i.field === 'program')).toBe(true);
    expect(interpretRow(raw({ program: 'حفظ', from: 'صقحة 4', to: 'صفحة 12' }), 21).issues.map((i) => i.message)).toEqual(
      expect.arrayContaining([expect.stringContaining('صقحة'), expect.stringContaining('والنطاق صفحات')]),
    );
    expect(interpretRow(raw({ from: 'البقرة 5', to: '' }), 21).issues[0]).toMatchObject({ level: 'error', field: 'to' });
    const v = interpretRow(raw({ from: 'نوح 1', to: 'القلم 40', pages: '7', attendance: '22', notes: 'انسحب في 16-11' }), 21);
    expect(v.issues.map((i) => i.field)).toEqual(['attendance', 'notes']);
    expect(v.issues.every((i) => i.level === 'warn')).toBe(true);
  });
});

describe('مطابقة الطلاب بأسماء الحلقة (D129)', () => {
  const roster: RosterStudent[] = [
    { id: '1', name: 'أحمد سالم محمد التجريبي', has_month_records: false },
    { id: '2', name: 'عبد الله يوسف خالد الزق', has_month_records: false },
    { id: '3', name: 'مجد أمجد عدنان ميلاد', has_month_records: true },
    { id: '4', name: 'محمد علي حسن', has_month_records: false },
    { id: '5', name: 'محمد علي حسين', has_month_records: false },
  ];
  it('مطابقة تامة بعد توحيد الهمزات والمسافات', () => {
    expect(matchStudent('احمد سالم  محمد التجريبي', roster)).toMatchObject({ kind: 'exact', student: { id: '1' } });
  });
  it('اسم أقصر بالكلمات نفسها وترتيبها', () => {
    expect(matchStudent('عبدالله الزق', roster)).toMatchObject({ kind: 'close', student: { id: '2' } });
    expect(matchStudent('مجد  ميلاد', roster)).toMatchObject({ kind: 'close', student: { id: '3' } });
  });
  it('إملاء متقارب واحد', () => {
    expect(matchStudent('أحمد سالم محمد التجريبى', roster).kind).toBe('exact');
    expect(matchStudent('أحمد سالم محمد التجريب', roster)).toMatchObject({ kind: 'close', reason: 'إملاء متقارب' });
  });
  it('غير الموجود وغير المحسوم: لا مطابقة، مع اقتراحات', () => {
    expect(matchStudent('زيد عمرو', roster)).toMatchObject({ kind: 'none' });
    const m = matchStudent('محمد علي', roster);
    expect(m.kind).toBe('none');
    if (m.kind === 'none') expect(m.suggestions.map((s) => s.id).sort()).toEqual(['4', '5']);
  });
});

describe('المعاينة', () => {
  it('الرصد اليومي في الشهر، والطالب المكرر، وفرق الترويسة والشهر', async () => {
    const p = await sampleSheet([
      [1, 'مجد ميلاد (منتظم)', 'تثبيت', 'البقرة 1', 'البقيرة 188', 28, '', 30, 20, 15, ''],
      [2, 'أحمد سالم محمد التجريبي', 'حفظ', 'نوح 1', 'القلم 40', 7, 0, 1, 17, 15, ''],
      [3, 'احمد سالم محمد التجريبي', 'حفظ', 'نوح 1', 'القلم 40', 7, 0, 1, 17, 15, ''],
      [4, 'زيد عمرو', 'حفظ', 'نوح 1', 'نوح 10', 1, 0, 0, 3, 15, ''],
    ]);
    const pv = buildPreview(p, {
      roster: [
        { id: 'm', name: 'مجد أمجد عدنان ميلاد', has_month_records: true },
        { id: 'a', name: 'أحمد سالم محمد التجريبي', has_month_records: false },
      ],
      teacher: 'معلم آخر تماماً',
      center: 'النور',
      month: 10,
    });
    expect(pv.headerIssues.map((i) => i.message)).toEqual([expect.stringContaining('المحفظ في الملف'), expect.stringContaining('خطة شهر 12')]);
    expect(pv.rows.map((r) => r.level)).toEqual(['error', 'error', 'error', 'error']);
    expect(pv.rows[0]!.issues.map((i) => i.message)).toEqual(expect.arrayContaining([expect.stringContaining('البقيرة'), expect.stringContaining('رصد يومي')]));
    expect(pv.rows[1]!.issues.some((i) => i.message.includes('أكثر من صف'))).toBe(true);
    expect(pv.rows[3]!.match.kind).toBe('none');
    expect(pv.counts).toEqual({ ok: 0, warn: 0, error: 4 });
  });

  it('صف سليم مطابَق: جاهز', async () => {
    const p = await sampleSheet([[1, 'أحمد سالم محمد التجريبي (منتظم)', 'حفظ', 'نوح 1', 'القلم 40', 7, 0, 1, 17, 15, '']]);
    const pv = buildPreview(p, { roster: [{ id: 'a', name: 'أحمد سالم محمد التجريبي', has_month_records: false }], teacher: 'معلم تجريبي أول', center: 'مركز النور', month: 11 });
    expect(pv.headerIssues).toEqual([]);
    expect(pv.rows[0]!.level).toBe('ok');
  });
});
