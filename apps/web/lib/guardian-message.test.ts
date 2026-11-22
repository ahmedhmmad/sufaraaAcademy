import { describe, expect, it } from 'vitest';
import { guardianMessage, rangeText } from './guardian-message';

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
