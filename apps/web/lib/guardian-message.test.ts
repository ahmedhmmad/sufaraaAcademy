import { describe, expect, it } from 'vitest';
import { guardianMessage, guardianText, rangeText } from './guardian-message';

describe('الرسالة الشهرية (D157)', () => {
  const p = {
    kind: 'monthly' as const,
    student: 'زياد السقا',
    gender: 'm',
    circle: 'حلقة البقرة',
    circle_type: 'hifz',
    teacher: 'أحمد محمود',
    work_date: '2026-11-23',
    attendance: null,
    work: [],
    monthly: { current_juz: 3, total_new_quarters: 168, month_new_quarters: 48, attendance: { present: 18, late: 1, absent: 2, excused: 0 }, plan_kind: 'new_memorization', plan_quarters: 80, plan_done: 48 },
  };
  it('بيانات بطاقة الإنجاز للشهر، والحضور عدداً بلا معذور صفر', () =>
    expect(guardianText(p)).toBe(
      [
        'السلام عليكم ورحمة الله وبركاته',
        'ولي أمر الطالب: زياد السقا',
        'التقرير الشهري — حلقة البقرة — نوفمبر 2026:',
        '• الجزء الحالي: 3',
        '• الحفظ الكلي: 42 صفحة',
        '• حفظ الشهر: 12 صفحة',
        '• الحضور: حاضر 18، متأخر 1، غائب 2',
        '• خطة الشهر (حفظ): 20 صفحة، أُنجز منها 12 صفحة (60%)',
        'المعلم: أحمد محمود — أكاديمية سفراء القرآن',
      ].join('\n'),
    ));
  it('بلا خطة ولا حضور، والدورة بلا حفظ', () => {
    const m = guardianText({ ...p, circle_type: 'course', monthly: { ...p.monthly, plan_quarters: null, attendance: { present: 0, late: 0, absent: 0, excused: 0 } } });
    expect(m).toContain('• الحضور: لم يُسجَّل بعد');
    expect(m).not.toContain('خطة الشهر');
    expect(m).not.toContain('الحفظ الكلي');
  });
  it('اليومية كما هي', () => expect(guardianText({ ...p, kind: 'daily', work: [] })).toContain('تقرير حلقة البقرة ليوم'));
});

describe('guardianMessage (D146)', () => {
  const base = {
    student: 'زياد السقا',
    gender: 'm',
    circle: 'حلقة البقرة',
    circle_type: 'hifz',
    teacher: 'أحمد محمود',
    work_date: '2026-11-21',
    attendance: 'present',
    work: [
      { kind: 'review', quarters: 8, start_idx: null, end_idx: null, note: 'أحسنت', book: null },
      { kind: 'new_memorization', quarters: 4, start_idx: 8, end_idx: 12, note: 'أحسنت', book: null },
    ],
  };

  it('«لم يحفظ» و«لم يراجع» (D185) بعد الأعمال، والنوع المسجَّل لا يُكرَّر', () => {
    const m = guardianMessage({ ...base, work: [], missed: ['new_memorization', 'review'] });
    expect(m).toContain('• الحفظ الجديد: لم يحفظ');
    expect(m).toContain('• المراجعة: لم يراجع');
    expect(guardianMessage({ ...base, missed: ['review'] })).not.toContain('لم يراجع');
  });

  it('يكتب الحضور ثم الحفظ الجديد بالآيات ثم المراجعة، وملاحظة المعلم مرة واحدة', () => {
    expect(guardianMessage(base)).toBe(
      [
        'السلام عليكم ورحمة الله وبركاته',
        'ولي أمر الطالب: زياد السقا',
        'تقرير حلقة البقرة ليوم السبت 2026/11/21:',
        '• الحضور: حاضر',
        '• الحفظ الجديد: من سورة البقرة آية 1 إلى آية 5 (صفحة)',
        '• المراجعة: صفحتان',
        '• ملاحظة المعلم: أحسنت',
        'المعلم: أحمد محمود — أكاديمية سفراء القرآن',
      ].join('\n'),
    );
  });

  it('الطالبة، والقراءة باسم الكتاب، ولا سطر لما لا عمل له', () => {
    const m = guardianMessage({ ...base, gender: 'f', attendance: null, work: [{ kind: 'reading', quarters: 12, start_idx: null, end_idx: null, note: null, book: 'القراءة العربية' }] });
    expect(m).toContain('ولي أمر الطالبة: زياد السقا');
    expect(m).toContain('• القراءة: القراءة العربية: 3 صفحات');
    expect(m).not.toContain('الحضور');
    expect(m).not.toContain('ملاحظة');
  });

  it('الدورة: الحضور وملاحظته دون صفحات', () => {
    const m = guardianMessage({ ...base, circle: 'دورة التجويد', circle_type: 'course', attendance: 'late', attendance_note: 'تأخر عشر دقائق', work: [] });
    expect(m).toContain('• الحضور: متأخر');
    expect(m).toContain('• ملاحظة المعلم: تأخر عشر دقائق');
  });

  it('النطاق عبر سورتين بلا شرطة', () => {
    expect(rangeText(7, 9)).toBe('من سورة الفاتحة آية 7 إلى سورة البقرة آية 2');
    expect(rangeText(null, 5)).toBeNull();
  });
});
