// ملف مصطنع ببنية نموذج تقرير شهر المعلم (الترويسة صورة في 1–5، ثم تسميات مدموجة، ورأس بصفين، وصفوف فارغة مرقّمة).
// أسماء وهمية: ملفات المعلمين الحقيقية فيها أسماء طلاب فلا تدخل المستودع (spec/91 §7).
import ExcelJS from 'exceljs';
import { describe, expect, it } from 'vitest';
import { quranIndex } from '@/lib/quran';
import {
  aiCellsOf, applyCellFixes, endSuggestions, unsavedRows,
  quranRangePages,
  buildPreview, gridFromWorksheet, interpretRow, matchStudent, parseAmount, parseEnd, parseGrid, programOf, resolveSurah, toImportRow, matchCircle, namesMatch,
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
    expect(v.issues.map((i) => i.field)).toEqual(['to']);
  });

  it('«من» و«إلى» على عمودين (السورة | الآية) برأس مدموج أو مكرر: تُجمع الخليتان', () => {
    const head1 = ['م', 'اسم الطالب/ـة رباعي', 'برنامج الطالب', 'الحفظ الجديد', '', '', '', '', 'عدد صفحات المراجعة', 'عدد أيام الحضور'];
    for (const repeat of [false, true]) {
      const head2 = ['', '', '', 'من السورة آية رقم', repeat ? 'من السورة آية رقم' : '', 'إلى السورة آية رقم', repeat ? 'إلى السورة آية رقم' : '', 'عدد الصفحات', '', ''];
      const p = parseGrid([head1, head2, ['1', 'طالب تجريبي', 'تحفيظ', 'النمل', '1', 'النمل', '7', '0.5', '0', '2']]);
      if ('error' in p) throw new Error(p.error);
      expect(p.rows[0]!.cells).toMatchObject({ from: 'النمل 1', to: 'النمل 7', pages: '0.5', review: '0', attendance: '2' });
      expect(interpretRow(p.rows[0]!, 21).issues).toEqual([]);
    }
  });

  it('شرطة زائدة بعد الآية أو قبلها («الحجر1-»، «التوبة ٩٤-»)', () => {
    expect(parseEnd('الحجر1-')).toMatchObject({ kind: 'quran', end: { surah: 15, ayah: 1 } });
    expect(parseEnd('التوبة ٩٤-')).toMatchObject({ kind: 'quran', end: { surah: 9, ayah: 94 } });
    expect(parseEnd('-المائدة 46')).toMatchObject({ kind: 'quran', end: { surah: 5, ayah: 46 } });
  });

  it('الآية قبل اسم السورة («1 الشعراء» يظهر في الخلية «الشعراء 1») تُقرأ آيةً', () => {
    expect(parseEnd('1 الشعراء')).toMatchObject({ kind: 'quran', end: { surah: 26, ayah: 1 } });
    expect(parseEnd('32 - الفرقان')).toMatchObject({ kind: 'quran', end: { surah: 25, ayah: 32 } });
    const v = interpretRow(raw({ from: '1 الشعراء', to: 'الفرقان 32', pages: '13' }), 21);
    expect(v.issues).toEqual([]);
  });

  it('رقمان مجردان («28» إلى «35») صفحات كتاب لا سورتان (ملف «قراءة عربية»)', () => {
    const v = interpretRow(raw({ program: 'قراءة عربية', from: '28', to: '35', pages: '7' }), 23);
    expect(v.range).toEqual({ kind: 'pages', from: 28, to: 35 });
    expect(v.issues.filter((i) => i.level === 'error')).toEqual([]);
    expect(toImportRow(v, { student_id: 's', measure: 'book' }).row?.reading).toEqual({ from: 28, to: 35 });
    // وفي برنامج بالسور يُنبَّه على عدم الاتساق لا على «سورة غير معروفة»
    const q = interpretRow(raw({ program: 'تحفيظ', from: '28', to: '35', pages: '7' }), 23);
    expect(q.issues.map((i) => i.message).join(' ')).not.toMatch(/سورة غير معروفة/);
  });

  it('القاعدة النورانية: «القاعدة من ص١» إلى «الى43» صفحات، وكلمة في عمود الصفحات تذهب للملاحظات', () => {
    const v = interpretRow(raw({ program: '', from: 'القاعدة من ص١', to: 'الى43', pages: 'اختبرت', notes: '' }), 22);
    expect(v.range).toEqual({ kind: 'pages', from: 1, to: 43 });
    expect(v.issues.filter((i) => i.level === 'error')).toEqual([]);
    expect(v.pages).toBeNull();
    expect(v.notes).toBe('اختبرت');
    expect(toImportRow(v, { student_id: 's', measure: 'book' }).row?.reading).toEqual({ from: 1, to: 43 });
    expect(interpretRow(raw({ from: 'القاعدة من ص١', to: 'الى30', pages: '30' }), 22).pages).toBe(30);
  });

  it('النطاق المعكوس داخل سورة واحدة خطأ يُصحَّح قبل الحفظ (الخادم يرفضه: «المقدار غير صالح»)', () => {
    const v = interpretRow(raw({ from: 'المجادلة 11', to: 'المجادلة 2', pages: '2' }), 21);
    expect(v.issues).toContainEqual(expect.objectContaining({ field: 'to', level: 'error' }));
    expect(toImportRow(v, { student_id: 's', measure: 'quran' }).row).toBeNull();
    expect(aiCellsOf([v]).map((c) => c.id)).toContain('11:to');
  });

  it('خلايا صورة المالك بكل صيغها (ومنها علامات الاتجاه الخفية) تُقرأ بآيتها', () => {
    const cells: [string, number, number][] = [
      ['الانشقاق', 84, 1], ['الشرح', 94, 1], ['الصف', 61, 1], ['العلق', 96, 1], ['الأعلى', 87, 1], ['الجن', 72, 13],
      ['المطففين', 83, 34], ['المجادلة', 58, 22], ['الليل', 92, 15], ['النبأ', 78, 40], ['نوح', 71, 28],
    ];
    for (const [s, surah, a] of cells) {
      const ar = String(a).replace(/\d/g, (d) => '٠١٢٣٤٥٦٧٨٩'[+d]!);
      for (const t of [`${s} - ${a}`, `${a} - ${s}`, `${s}-${a}`, `${a}-${s}`, `${s} ${a}`, `${a} ${s}`, `‏${s} - ${a}‏`, `${s} - ${a}‎`, `‫${a} - ${s}‬`, `${s} - ${a}`, `${s} – ${a}`, `${s} - ${ar}`]) {
        expect(parseEnd(t), JSON.stringify(t)).toMatchObject({ kind: 'quran', end: { surah, ayah: a } });
      }
    }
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
  it('اسم أول مختلف لا يُربط آلياً ولو تقارب الإملاء (أخوان)', () => {
    const r2 = [...roster, { id: '6', name: 'أحمد هيثم جرادة', has_month_records: false }];
    const m = matchStudent('محمود هيثم جرادة', r2);
    expect(m.kind).toBe('none');
    if (m.kind === 'none') expect(m.suggestions.map((s) => s.id)).toContain('6');
    expect(matchStudent('احمد هيثم جراده', r2)).toMatchObject({ kind: 'exact', student: { id: '6' } });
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

describe('صف الحفظ بحسب طريقة قياس البرنامج (م-2)', () => {
  it('التحفيظ: حفظ بنطاقه وأرباعه، ومراجعة، واتجاه، وأجزاء، وخطة بالأرباع', () => {
    const v = interpretRow(raw({ from: 'الناس', to: 'البلد تمت', pages: '11', review: '5', juz: '0', attendance: '18', plan: '0.5', notes: 'جيد' }), 22);
    const { row, blockers } = toImportRow(v, { student_id: 's', measure: 'quran' });
    expect(blockers).toEqual([]);
    expect(row).toEqual({
      row: 11, student_id: 's', new: { start_idx: quranIndex(114, 1), end_idx: quranIndex(90, 20), quarters: 44 }, direction: 'desc',
      review_quarters: 20, memorized_juz: 0, attendance: 18, plan_quarters: 2, notes: 'جيد',
    });
  });
  it('«السورة تمت» في البداية: من أول السورة التالية في الاتجاه', () => {
    const v = interpretRow(raw({ from: 'المرسلات تمت', to: 'الملك 1', pages: '20' }), 22);
    expect(toImportRow(v, { student_id: 's', measure: 'quran' }).row?.new).toEqual({ start_idx: quranIndex(76, 1), end_idx: quranIndex(67, 1), quarters: 80 });
  });
  it('الكتاب: قراءة من صفحة إلى صفحة، والمراجعة لا تُكتب', () => {
    const r = toImportRow(interpretRow(raw({ program: 'قراءة عربية', from: 'ص 6', to: 'ص 12', pages: '7', review: '2' }), 22), { student_id: 's', measure: 'book' });
    expect(r.row?.reading).toEqual({ from: 6, to: 12 });
    expect(r.dropped).toEqual(['المراجعة']);
  });
  it('التثبيت: صفحات ونطاقه، والأجزاء', () => {
    const r = toImportRow(interpretRow(raw({ program: 'تثبيت', from: 'آل عمران 14', to: 'النساء 23', pages: '30', juz: '30' }), 22), { student_id: 's', measure: 'pages' });
    expect(r.row?.tathbeet).toEqual({ start_idx: quranIndex(3, 14), end_idx: quranIndex(4, 23), quarters: 120 });
    expect(r.row?.memorized_juz).toBe(30);
  });
  it('ما يمنع الحفظ: صفحات كتاب لبرنامج بالسور، وصفحات فارغة، وخطأ في النطاق', () => {
    expect(toImportRow(interpretRow(raw({ from: 'صفحة 4', to: 'صفحة 12', pages: '8' }), 22), { student_id: 's', measure: 'quran' }).blockers[0]).toContain('النطاق صفحات');
    expect(toImportRow(interpretRow(raw({ from: 'نوح 1', to: 'القلم 40' }), 22), { student_id: 's', measure: 'quran' }).blockers).toEqual(['عدد الصفحات فارغ']);
    const bad = toImportRow(interpretRow(raw({ from: 'سورة مجهولة جداً 3', to: 'القلم 40', pages: '2' }), 22), { student_id: 's', measure: 'quran' });
    expect(bad.row).toBeNull();
    expect(bad.blockers[0]).toContain('سورة غير معروفة');
  });
});

describe('حلقة الملف من ترويسته (م-4)', () => {
  const circles = [
    { id: 'c1', name: 'حلقة العصر', center: 'أبو الدرداء', teachers: ['محمد إبراهيم كمال التجريبي'] },
    { id: 'c2', name: 'حلقة المغرب', center: 'أبو الدرداء', teachers: ['أنس طه سعيد التجريبي'] },
    { id: 'c3', name: 'حلقة ثانية', center: 'النور', teachers: ['أنس طه سعيد التجريبي'] },
  ];
  it('المعلم والمركز يحددانها، و«مركز» في أول الاسم لا يُحسب', () => {
    expect(matchCircle({ teacher: 'محمد ابراهيم كمال التجريبي', center: 'مركز أبو الدرداء' }, circles).circle?.id).toBe('c1');
    expect(matchCircle({ teacher: 'أنس طه سعيد التجريبي', center: 'مركز ابو الدرداء' }, circles).circle?.id).toBe('c2');
  });
  it('معلم بحلقتين بلا مركز: لا تتحدد، والمرشحتان', () => {
    const m = matchCircle({ teacher: 'أنس التجريبي', center: null }, circles);
    expect(m.circle).toBeNull();
    expect(m.candidates.map((c) => c.id)).toEqual(['c2', 'c3']);
  });
  it('اسم بخطأ في وسطه («طع» بدل «طه»): بالاسم الأول والأخير، واسم آخر لا يطابق', () => {
    expect(matchCircle({ teacher: 'أنس طع سعيد التجريبي', center: 'أبو الدرداء' }, circles).circle?.id).toBe('c2');
    expect(matchCircle({ teacher: 'زيد عمرو', center: 'أبو الدرداء' }, circles).circle).toBeNull();
    expect(namesMatch('مركز النور', 'النور')).toBe(true);
  });
  it('اتساق الصفحات مع النطاق، وخلايا الذكاء بسياق صفها بلا اسم', () => {
    expect(quranRangePages({ from: { surah: 73, name: 'المزمل', ayah: 1, done: false }, to: { surah: 73, name: 'المزمل', ayah: 20, done: false }, descending: false })).toBeCloseTo(1, 0);
    const desc = quranRangePages({ from: { surah: 90, name: 'البلد', ayah: 1, done: false }, to: { surah: 78, name: 'النبأ', ayah: 40, done: false }, descending: true })!;
    expect(desc).toBeGreaterThan(9);
    expect(desc).toBeLessThan(15);
    const ok = interpretRow(raw({ name: 'طالب تجريبي', program: 'تحفيظ', from: 'المزمل 1', to: 'المزمل 20', pages: '1' }), 22);
    expect(ok.issues).toEqual([]);
    const bad = interpretRow(raw({ name: 'طالب تجريبي', program: 'تحفيظ', from: 'البقرة 1', to: 'البقرة 20', pages: '15' }), 22);
    expect(bad.issues.map((i) => i.field)).toEqual(['pages']);
    const cells = aiCellsOf([bad]);
    expect(cells.map((c) => c.id)).toEqual([`${bad.row}:from`, `${bad.row}:to`]);
    expect(cells[0]!.context).toEqual({ program: 'تحفيظ', from: 'البقرة 1', to: 'البقرة 20', pages: '15' });
    expect(JSON.stringify(cells)).not.toContain('طالب');
  });
});

describe('صفوف لا تسقط من الملف (spec/135 م-1)', () => {
  const imp = (c: Partial<RawRow['cells']>) => toImportRow(interpretRow(raw(c), 22), { student_id: 's', measure: 'quran' });
  const base = { from: 'البقرة 1', to: 'البقرة 134', pages: '20' };

  it('الأجزاء بكسر: المكتمل منها، والأصل في الملاحظات، والصف يُحفظ (AC-SG1)', () => {
    const v = interpretRow(raw({ ...base, juz: '1.5', notes: 'جيد' }), 22);
    expect(v.juz).toBe(1);
    expect(v.issues.filter((i) => i.field === 'juz').map((i) => i.level)).toEqual(['warn']);
    const r = imp({ ...base, juz: '1.5', notes: 'جيد' });
    expect(r.blockers).toEqual([]);
    expect(r.row).toMatchObject({ memorized_juz: 1, notes: 'جيد؛ الأجزاء المحفوظة في الملف: 1.5' });
    expect(imp({ ...base, juz: '٠٫٥' }).row).toMatchObject({ memorized_juz: 0, notes: 'الأجزاء المحفوظة في الملف: 0.5' });
    expect(imp({ ...base, juz: '5' }).row?.notes).toBeUndefined();
  });

  it('أجزاء غير مقروءة أو فوق 30: لا تُكتب، وباقي الصف يُحفظ (AC-SG2)', () => {
    for (const juz of ['متميزة', '.', '45', '30.5']) {
      const r = imp({ ...base, juz });
      expect(r.blockers).toEqual([]);
      expect(r.row).toMatchObject({ new: { quarters: 80 } });
      expect(r.row).not.toHaveProperty('memorized_juz');
      expect(interpretRow(raw({ ...base, juz }), 22).issues.some((i) => i.field === 'juz' && i.level === 'warn')).toBe(true);
    }
  });

  const sug = (c: Partial<RawRow['cells']>) => endSuggestions([interpretRow(raw(c), 22)]).map((x) => x.value);
  it('نهاية بلا سورة، وآية بعد آخر السورة: اقتراح ولا كتابة قبل قبوله (AC-SG3)', () => {
    expect(sug({ from: 'التوبة 1', to: '61', pages: '10' })).toEqual(['التوبة 61']);
    expect(sug({ from: 'الغاشية 1', to: 'المطففين 41', pages: '4' })).toEqual(['المطففين 36']);
    expect(imp({ from: 'التوبة 1', to: '61', pages: '10' }).row).toBeNull();
    expect(imp({ from: 'الغاشية 1', to: 'المطففين 41', pages: '4' }).row).toBeNull();
  });

  it('لا اقتراح لما لا يُحسم: آية قبل البداية أو خارج السورة، وبداية غير مفهومة، وصفحات كتاب، ونطاق سليم', () => {
    expect(sug({ from: 'التوبة 80', to: '61', pages: '10' })).toEqual([]);
    expect(sug({ from: 'الملك 1', to: '61', pages: '10' })).toEqual([]);
    expect(sug({ from: 'التوبة تمت', to: '61', pages: '10' })).toEqual([]);
    expect(sug({ from: 'كلام', to: '61', pages: '10' })).toEqual([]);
    expect(sug({ from: '28', to: '35', pages: '8' })).toEqual([]);
    expect(sug({ from: 'التوبة 1', to: 'كلام 61', pages: '10' })).toEqual([]);
    expect(sug({ ...base })).toEqual([]);
  });

  it('من لن يُحفظ: الخطأ والمتخطّى بسببهما، لا من أُبقي رصده اليومي (AC-SG4)', () => {
    const r = (row: number, state: 'ok' | 'warn' | 'error' | 'skip', x: Partial<{ kept: boolean; errors: string[]; student_id: string | null }> = {}) =>
      ({ row, name: `طالب ${row}`, student_id: 'u1', kept: false, errors: [], state, ...x });
    expect(unsavedRows([
      r(1, 'ok'), r(2, 'warn'), r(3, 'error', { errors: ['خطأ أول', 'خطأ ثان'] }), r(4, 'skip', { student_id: null }), r(5, 'skip', { kept: true }), r(6, 'error', { student_id: 'new:6' }),
    ])).toEqual([
      { row: 3, name: 'طالب 3', student_id: 'u1', reason: 'خطأ أول؛ خطأ ثان' },
      { row: 4, name: 'طالب 4', reason: 'تخطّاه من رفع الملف' },
      { row: 6, name: 'طالب 6', reason: 'لم يُحسم' },
    ]);
  });

  it('ملف فيه الحالات كلها: تدخل صفوفه كلها بعد قبول الاقتراحين (AC-SG5)', async () => {
    const sheet = await sampleSheet([
      [1, 'سالم تجريبي الأول', 'حفظ', 'البقرة 1', 'البقرة 134', 20, 10, 0.5, 15, 10, ''],
      [2, 'ماهر تجريبي الثاني', 'حفظ', 'الغاشية 1', 'المطففين 41', 4, 7, 0.5, 10, 7, ''],
      [3, 'عادل تجريبي الثالث', 'حفظ', 'التوبة 1', 61, 10, 15, 20, 10, 10, ''],
      [4, 'هاني تجريبي الرابع', 'حفظ', 'البروج 1', 'الطففين', 3, 6, 4.5, 10, 5, 'جيد'],
    ]);
    const rows = (s: ParsedSheet) => s.rows.map((r) => toImportRow(interpretRow(r, s.header.working_days), { student_id: String(r.row), measure: 'quran' }).row);
    expect(rows(sheet).map((r) => !!r)).toEqual([true, false, false, true]);
    const s = endSuggestions(sheet.rows.map((r) => interpretRow(r, sheet.header.working_days)));
    const fixed = rows(applyCellFixes(sheet, Object.fromEntries(s.map((x) => [x.id, x.value]))));
    expect(fixed.every(Boolean)).toBe(true);
    expect(fixed[1]!.new).toEqual({ start_idx: quranIndex(88, 1), end_idx: quranIndex(83, 36), quarters: 16 });
    expect(fixed[2]!.new).toEqual({ start_idx: quranIndex(9, 1), end_idx: quranIndex(9, 61), quarters: 40 });
  });
});
