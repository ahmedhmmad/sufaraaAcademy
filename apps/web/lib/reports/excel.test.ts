import ExcelJS from 'exceljs';
import { describe, expect, it } from 'vitest';
import { formatAyah, formatMemorized, formatPhone, formatTime, monthParam, paginate, reportTitle, type CircleExport } from './circle-export';
import { buildCircleWorkbook } from './excel';

function sample(type: 'hifz' | 'course'): CircleExport {
  return {
    period: '2026-10-01',
    period_end: '2026-10-31',
    circle: { id: 'c1', name: type === 'hifz' ? 'حلقة الفجر' : 'دورة التجويد', type, curriculum: 'تحفة الأطفال', start_date: '2026-09-15', location: null, schedule_note: null },
    center: { id: 'ce', name: 'مركز أ' },
    teacher: { id: 't', name: 'أحمد محمود', whatsapp: '+201000000003' },
    report: null,
    time: '16:00–18:00',
    working_days: 22,
    teacher_absent_days: 2,
    rows: [
      { student_id: 's1', name: 'طالب أول', birth_date: '2012-03-04', new_quarters: 10, review_quarters: 8, from_idx: 1, to_idx: 20, memorized_juz: 7, completed_quran: false, attendance_days: 18, absence_days: 3, notes: 'ممتاز' },
      { student_id: 's2', name: 'طالب ثان', birth_date: null, new_quarters: 0, review_quarters: 0, from_idx: null, to_idx: null, memorized_juz: null, completed_quran: false, attendance_days: 0, absence_days: 0, notes: null },
    ],
  };
}

async function roundTrip(d: CircleExport) {
  const buf = await buildCircleWorkbook(d).xlsx.writeBuffer();
  const wb = new ExcelJS.Workbook();
  await wb.xlsx.load(buf);
  return wb.worksheets[0]!;
}

describe('قيم العرض', () => {
  it('العنوان بصيغة النموذج', () => expect(reportTitle('2026-10-01')).toBe('تقرير شهر(10) 2026'));
  it('الموضع: السورة ورقم الآية', () => {
    expect(formatAyah(1)).toBe('الفاتحة 1');
    expect(formatAyah(20)).toBe('البقرة 13');
    expect(formatAyah(null)).toBe('—');
  });
  it('الحفظ بالكامل', () => {
    expect(formatMemorized({ memorized_juz: 7, completed_quran: false })).toBe('7 أجزاء');
    expect(formatMemorized({ memorized_juz: 2, completed_quran: false })).toBe('جزءان');
    expect(formatMemorized({ memorized_juz: 25, completed_quran: false })).toBe('25 جزءاً');
    expect(formatMemorized({ memorized_juz: 30, completed_quran: true })).toBe('القرآن كاملاً');
  });
  it('الجوال بصيغة 00 والوقت نصاً عربياً (لا ينقلبان في سطر من اليمين لليسار)', () => {
    expect(formatPhone('+201012345678')).toBe('00201012345678');
    expect(formatPhone(null)).toBe('—');
    expect(formatTime('16:00–18:00، 19:00–20:30')).toBe('من 16:00 إلى 18:00، من 19:00 إلى 20:30');
    expect(formatTime('بعد العصر')).toBe('بعد العصر');
  });
  it('معامل الشهر', () => {
    expect(monthParam('2026-10')).toBe('2026-10-01');
    expect(monthParam('2026-13')).toBeNull();
    expect(monthParam("2026-10'; drop")).toBeNull();
  });
});

describe('Excel التحفيظ (نموذج الأكاديمية)', () => {
  it('ورقة من اليمين لليسار، والعنوان مدموج A2:L2', async () => {
    const ws = await roundTrip(sample('hifz'));
    expect(ws.views[0]?.rightToLeft).toBe(true);
    expect(ws.getCell('A2').value).toBe('تقرير شهر(10) 2026');
    expect(ws.getCell('M2').isMerged).toBe(true);
  });
  it('الترويسة: المحفظ والواتساب والوقت | الغياب والدوام والمركز', async () => {
    const ws = await roundTrip(sample('hifz'));
    expect(ws.getCell('B3').text).toBe('اسم المحفظ/ـة : أحمد محمود');
    expect(ws.getCell('B4').text).toBe('رقم الواتساب : 00201000000003');
    expect(ws.getCell('B5').text).toBe('وقت التحفيظ : من 16:00 إلى 18:00');
    expect(ws.getCell('I3').text).toBe('أيام الغياب : 2');
    expect(ws.getCell('I4').text).toBe('عدد أيام الدوام : 22');
    expect(ws.getCell('I5').text).toBe('اسم المركز : مركز أ');
  });
  it('رؤوس الجدول في الصفين 7 و8 بالتعبئة الصفراء', async () => {
    const ws = await roundTrip(sample('hifz'));
    expect(ws.getCell('A7').value).toBe('م');
    expect(ws.getCell('C7').value).toBe('برنامج الطالب');
    expect(ws.getCell('D7').value).toBe('الحفظ الجديد');
    expect(ws.getCell('D8').value).toBe('من السورة آية رقم');
    expect(ws.getCell('F8').value).toBe('إلى السورة آية رقم');
    expect(ws.getCell('H8').value).toBe('عدد الصفحات');
    expect(ws.getCell('I7').text).toBe('عدد صفحات المراجعة');
    expect(ws.getCell('J7').value).toBe('الحفظ بالكامل');
    expect(ws.getCell('L7').value).toBe('عدد أيام الحضور');
    expect(ws.getCell('M7').value).toBe('ملاحظات');
    expect((ws.getCell('A7').fill as ExcelJS.FillPattern).fgColor?.argb).toBe('FFC9972B'); // الذهبي (الهوية) بدل الأصفر
    expect((ws.getCell('A10').fill as ExcelJS.FillPattern).fgColor?.argb).toBe('FFEEF2FB'); // التظليل الكحلي الفاتح
    expect(ws.getCell('B9').font.color?.argb).toBe('FF0F2352'); // النص كحلي
  });
  it('صف الطالب بقيمه', async () => {
    const ws = await roundTrip(sample('hifz'));
    expect(ws.getCell('A9').value).toBe(1);
    expect(ws.getCell('B9').value).toBe('طالب أول');
    expect(ws.getCell('C9').value).toBe('تحفيظ');
    expect(ws.getCell('D9').value).toBe('الفاتحة 1');
    expect(ws.getCell('F9').value).toBe('البقرة 13');
    expect(ws.getCell('H9').value).toBe(2.5);
    expect(ws.getCell('I9').value).toBe(2);
    expect(ws.getCell('J9').value).toBe('7 أجزاء');
    expect(ws.getCell('L9').value).toBe(19); // أيام الدوام (22) − أيام غياب الطالب (3)
    expect(ws.getCell('M9').value).toBe('ممتاز');
    expect(ws.getCell('D10').value).toBe('—');
  });
});

describe('Excel الدورة (بتعديلات المالك)', () => {
  it('الترويسة: المعلم واسم الدورة والوقت | الكتاب المقرر والدوام والمركز وتاريخ البداية', async () => {
    const ws = await roundTrip(sample('course'));
    expect(ws.getCell('B3').text).toBe('اسم المعلم/ـة : أحمد محمود');
    expect(ws.getCell('B4').text).toBe('اسم الدورة : دورة التجويد');
    expect(ws.getCell('B5').text).toBe('وقت الدورة : من 16:00 إلى 18:00');
    expect(ws.getCell('H3').text).toBe('الكتاب المقرر : تحفة الأطفال');
    expect(ws.getCell('H4').text).toBe('عدد أيام الدوام : 22');
    expect(ws.getCell('H5').text).toBe('اسم المركز : مركز أ');
    expect(ws.getCell('H6').text).toBe('تاريخ بداية الدورة : 2026/09/15');
  });
  it('الجدول: الاسم وتاريخ الميلاد والحضور والغياب', async () => {
    const ws = await roundTrip(sample('course'));
    expect(ws.getCell('A8').value).toBe('م');
    expect(ws.getCell('B8').text).toBe('اسم الطالب/ـة رباعي');
    expect(ws.getCell('C8').value).toBe('تاريخ الميلاد');
    expect(ws.getCell('G8').value).toBe('عدد أيام الحضور');
    expect(ws.getCell('J8').value).toBe('عدد أيام الغياب');
    expect(ws.getCell('C9').value).toBe('2012/03/04');
    expect(ws.getCell('G9').value).toBe(18);
    expect(ws.getCell('J9').value).toBe(3);
  });
  it('رقم الواتساب أسفل الصفحة لا في الترويسة', async () => {
    const ws = await roundTrip(sample('course'));
    expect(ws.getCell('B12').text).toBe('رقم الواتساب : 00201000000003');
    const texts: string[] = [];
    for (let r = 3; r <= 6; r++) texts.push(ws.getCell(`B${r}`).text, ws.getCell(`H${r}`).text);
    expect(texts.some((t) => t.startsWith('رقم الواتساب'))).toBe(false);
  });
});

describe('تقسيم صفحات PDF', () => {
  const opts = { first: 13, rest: 18, lastReserve: 3 };
  const n = (k: number) => Array.from({ length: k }, (_, i) => i);
  it('بلا طلاب: صفحة واحدة فارغة', () => expect(paginate([], opts)).toEqual([[]]));
  it('صفحة واحدة تتسع للتوقيعات', () => expect(paginate(n(10), opts).map((p) => p.length)).toEqual([10]));
  it('الأولى ممتلئة: التوقيعات تحتاج مكاناً فتُنقل صفوف للتالية', () => expect(paginate(n(13), opts).map((p) => p.length)).toEqual([10, 3]));
  it('صفحات متعددة', () => expect(paginate(n(26), opts).map((p) => p.length)).toEqual([13, 13]));
  it('لا يضيع صف ولا يتكرر', () => {
    for (const k of [0, 1, 12, 13, 14, 30, 31, 34, 60]) expect(paginate(n(k), opts).flat()).toEqual(n(k));
  });
});

describe('ملخص الشهر في الترويسة (D108)', () => {
  it('يظهر عدد اللقاءات والأنشطة والإنجازات في الترويسة إن أُدخلا، ويغيبان إن لم يُدخلا', async () => {
    const withSummary = { ...sample('course'), report: { id: 'r', status: 'draft', approved_at: null, lessons_done: 'الدرس 1\nالدرس 2', meetings_count: 6 } };
    const ws = await roundTrip(withSummary);
    const textOf = (w: ExcelJS.Worksheet) => {
      const out: string[] = [];
      for (let r = 1; r <= 12; r++) w.getRow(r).eachCell((c) => out.push(c.text));
      return out.join('|');
    };
    const text = textOf(ws);
    expect(text).toContain('عدد اللقاءات');
    expect(text).toContain('الدرس 1، الدرس 2');
    const plain = textOf(await roundTrip(sample('course')));
    expect(plain).not.toContain('الأنشطة والإنجازات');
  });
});

describe('الأنشطة والفعاليات في تقرير الحلقة (D141)', () => {
  const acts = [
    { id: 'a1', date: '2026-10-12', kind: 'honor' as const, kind_ar: 'حفل تكريم', title: 'تكريم الحفاظ', status: 'done' as const, attendees: 35, teacher_report: 'ح'.repeat(100), reason: null, honorees: [{ name: 'طالب أول', reason: 'أتمّ حفظ القرآن' }] },
    { id: 'a2', date: '2026-10-20', kind: 'trip' as const, kind_ar: 'رحلة', title: 'رحلة', status: 'not_done' as const, attendees: null, teacher_report: null, reason: 'المطر', honorees: [] },
  ];
  const texts = (ws: ExcelJS.Worksheet) => {
    const out: string[] = [];
    ws.eachRow((row) => row.eachCell((c) => out.push(String(c.value))));
    return out;
  };

  it('قسم الأنشطة والمكرَّمون بعد جدول الطلاب، والملاحظة الطويلة مختصرة، و«لم تُنفَّذ» بسببها', () => {
    const ws = buildCircleWorkbook({ ...sample('hifz'), activities: acts }).worksheets[0]!;
    const t = texts(ws);
    expect(t).toContain('الأنشطة والفعاليات');
    expect(t).toContain('المكرَّمون');
    expect(t).toContain('أتمّ حفظ القرآن');
    expect(t).toContain('لم تُنفَّذ: المطر');
    expect(t.find((x) => x.startsWith('ححح'))!.length).toBe(60);
  });

  it('بلا فعاليات لا يظهر القسم', () => {
    expect(texts(buildCircleWorkbook(sample('course')).worksheets[0]!)).not.toContain('الأنشطة والفعاليات');
  });
});

describe('كتاب الدورة في تقريرها (D142)', () => {
  it('دورة بكتاب: عمودا صفحات الشهر ونسبة الإنجاز، والكتاب المقرر في الترويسة', () => {
    const d = sample('course');
    d.rows = d.rows.map((r, i) => ({ ...r, program_info: { name: 'كتاب', measure: 'book' as const, book_title: 'القراءة العربية', book_pages: 42 }, reading_from: i ? null : 1, reading_to: i ? null : 5, program_percent: i ? null : 11.9 }));
    const ws = buildCircleWorkbook(d).worksheets[0]!;
    const t: string[] = [];
    ws.eachRow((row) => row.eachCell((c) => t.push(c.value && typeof c.value === 'object' && 'richText' in c.value ? c.value.richText.map((x) => x.text).join('') : String(c.value))));
    expect(t).toContain('من 1 إلى 5');
    expect(t).toContain('12%');
    expect(t.some((x) => x.includes('القراءة العربية (42 صفحة)'))).toBe(true);
    expect(t).not.toContain('سورة القراءة الحالية');
  });
});
