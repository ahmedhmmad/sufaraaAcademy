import { describe, expect, it } from 'vitest';
import { guardianMessage, guardianText, rangeText } from './guardian-message';

describe('الرسالة الشهرية (D157، D195)', () => {
  const p = {
    kind: 'monthly' as const,
    student: 'زياد السقا',
    gender: 'm',
    circle: 'حلقة البقرة',
    circle_type: 'hifz',
    center: 'النور',
    teacher: 'أحمد محمود',
    work_date: '2026-11-23',
    attendance: null,
    work: [],
    monthly: {
      current_juz: 3,
      memorized_juz: 2,
      total_new_quarters: 168,
      month_new_quarters: 48,
      month_review_quarters: 80,
      attendance: { present: 18, late: 1, absent: 2, excused: 0 },
      present_days: 15,
      recorded_days: 18,
      teacher_notes: 'مجتهد',
      plan_kind: 'new_memorization',
      plan_quarters: 80,
      plan_done: 48,
    },
  };
  it('مكوّنات التقرير الشهري بترتيب دفتر المعلم', () =>
    expect(guardianText(p)).toBe(
      [
        'التقرير الشهري للطالب',
        'بطاقة إنجاز الطالب',
        'السلام عليكم ورحمة الله وبركاته',
        'ولي أمر الطالب: زياد السقا',
        'تقرير أداء الطالب خلال شهر نوفمبر 2026',
        'الجزء الحالي: 3',
        'عدد الأجزاء المحفوظة: 2',
        'مجموع حفظ الشهر: 12 صفحة',
        'مجموع مراجعة الشهر: 20 صفحة',
        'عدد أيام الحضور: 15 من 18',
        'خطة الشهر (حفظ): 20 صفحة، أُنجز منها 12 صفحة (60%)',
        'ملاحظات المعلم: مجتهد',
        'المعلم: أحمد محمود',
        'مركز النور / أكاديمية سفراء القرآن',
      ].join('\n'),
    ));
  it('بلا خطة ولا حضور، والدورة بلا حفظ ولا مراجعة', () => {
    const m = guardianText({ ...p, circle_type: 'course', monthly: { ...p.monthly, plan_quarters: null, present_days: 0, recorded_days: 0, teacher_notes: null } });
    expect(m).toContain('عدد أيام الحضور: لم يُسجَّل بعد');
    expect(m).toContain('ملاحظات المعلم: لا يوجد');
    expect(m).not.toContain('خطة الشهر');
    expect(m).not.toContain('مجموع حفظ الشهر');
    expect(m).not.toContain('عدد الأجزاء المحفوظة');
  });
  it('القراءة والتثبيت في الشهرية، وصفحات الدورة (D247)', () => {
    const h = guardianText({ ...p, monthly: { ...p.monthly, month_reading_quarters: 8, month_tathbeet_quarters: 12 } });
    expect(h).toContain('مجموع مراجعة الشهر: 20 صفحة\nمجموع تثبيت الشهر: 3 صفحات\nمجموع القراءة العربية للشهر: صفحتان\n');
    const c = guardianText({ ...p, circle_type: 'course', monthly: { ...p.monthly, month_reading_quarters: 40 } });
    expect(c).toContain('مجموع صفحات الشهر: 10 صفحات');
    expect(guardianText(p)).not.toContain('تثبيت الشهر');
  });

  it('اليومية مميَّزة عن الشهرية', () => {
    const d = guardianText({ ...p, kind: 'daily', work: [] });
    expect(d).toContain('التقرير اليومي للطالب');
    expect(d).not.toContain('الشهري');
    expect(guardianText(p)).not.toContain('اليومي');
    // طلب المالك 2026-12-08: بلا نجمات تنسيق واتساب
    expect(d).not.toContain('*');
    expect(guardianText(p)).not.toContain('*');
  });
});

describe('الرسالة اليومية (D146، D185، D195)', () => {
  const base = {
    student: 'زياد السقا',
    gender: 'm',
    circle: 'حلقة البقرة',
    circle_type: 'hifz',
    center: 'النور',
    teacher: 'أحمد محمود',
    work_date: '2026-11-21',
    attendance: 'present',
    work: [
      { kind: 'review', quarters: 8, start_idx: null, end_idx: null, note: 'أحسنت', book: null },
      { kind: 'new_memorization', quarters: 4, start_idx: 8, end_idx: 12, note: 'أحسنت', book: null },
      { kind: 'new_assignment', quarters: 4, start_idx: 13, end_idx: 20, note: null, book: null },
    ],
  };

  it('مكوّنات التقرير اليومي، بلا سطر الحلقة ولا اسم المعلم، واليوم والتاريخ في الذيل', () => {
    const m = guardianMessage(base);
    expect(m).toBe(
      [
        'التقرير اليومي للطالب',
        'السلام عليكم ورحمة الله وبركاته',
        'ولي أمر الطالب: زياد السقا',
        'تقرير أداء الطالب اليومي',
        'الحضور: حاضر',
        'الحفظ المنجز: من سورة البقرة آية 1 إلى آية 5 (صفحة)',
        'المراجعة: صفحتان',
        'الواجب: من سورة البقرة آية 6 إلى آية 13 (صفحة)',
        'ملاحظات المعلم: أحسنت',
        'مركز النور / أكاديمية سفراء القرآن',
        'السبت 2026/11/21',
      ].join('\n'),
    );
    expect(m).not.toContain('حلقة البقرة');
    expect(m).not.toContain('أحمد محمود');
  });

  it('«لم يحفظ» و«لم يراجع» (D185) في مكانهما، والمسجَّل لا يُستبدل', () => {
    const m = guardianMessage({ ...base, work: [], missed: ['new_memorization', 'review'] });
    expect(m).toContain('الحفظ المنجز: لم يحفظ');
    expect(m).toContain('المراجعة: لم يراجع');
    expect(m).toContain('الواجب: لا يوجد');
    expect(guardianMessage({ ...base, missed: ['review'] })).toContain('المراجعة: صفحتان');
  });

  it('الطالبة، والقراءة باسم الكتاب، وبلا حضور مسجَّل', () => {
    const m = guardianMessage({ ...base, gender: 'f', attendance: null, circle_type: 'book', work: [{ kind: 'reading', quarters: 12, start_idx: null, end_idx: null, note: null, book: 'القراءة العربية' }] });
    expect(m).toContain('ولي أمر الطالبة: زياد السقا');
    expect(m).toContain('القراءة: القراءة العربية: 3 صفحات');
    expect(m).toContain('ملاحظات المعلم: لا يوجد');
  });

  it('الدورة: الحضور وملاحظته دون حفظ ولا مراجعة', () => {
    const m = guardianMessage({ ...base, circle: 'دورة التجويد', circle_type: 'course', attendance: 'late', attendance_note: 'تأخر عشر دقائق', work: [] });
    expect(m).toContain('الحضور: متأخر');
    expect(m).toContain('ملاحظات المعلم: تأخر عشر دقائق');
    expect(m).not.toContain('الحفظ المنجز');
  });

  it('النطاق عبر سورتين بلا شرطة', () => {
    expect(rangeText(7, 9)).toBe('من سورة الفاتحة آية 7 إلى سورة البقرة آية 2');
    expect(rangeText(null, 5)).toBeNull();
  });
});
