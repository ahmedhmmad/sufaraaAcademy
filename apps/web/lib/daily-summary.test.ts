import { describe, expect, it } from 'vitest';
import { circleLabel } from './circle-label';
import { dailySummaryText, pagesOf, type DailySummary } from './daily-summary';

const base: DailySummary = {
  date: '2026-11-21',
  type: 'hifz',
  circle: 'حلقة تاج الوقار',
  circleGender: 'f',
  center: 'مركز فاطمة الزهراء أم الدرداء',
  teacher: 'رنا حاتم بلاطة',
  teacherGender: 'f',
  enrolled: 52,
  present: 49,
  newQuarters: 276,
  reviewQuarters: 50,
  readingQuarters: 0,
  activities: [],
  honors: [],
};

describe('رسالة الإنجاز اليومي (D153)', () => {
  it('حلقة تحفيظ بشكل رسالة المالك', () =>
    expect(dailySummaryText(base)).toBe(
      [
        '✨ السبت || 21-11-2026م',
        '👑 حلقة تاج الوقار 👑',
        '• عدد المسجلات: 52 طالبة',
        '• عدد الحاضرات: 49 طالبة',
        '• صفحات القراءة العربية: 0 صفحة',
        '• صفحات المراجعة: 12.5 صفحة',
        '• صفحات الحفظ: 69 صفحة',
        '• صفحات التثبيت: 0 صفحة',
        'المحفظة: رنا حاتم بلاطة',
        'مركز فاطمة الزهراء أم الدرداء',
        '✨✨✨✨✨✨✨✨✨',
      ].join('\n'),
    ));

  it('الأنشطة والتكريم إن عُقدت، والتكريم بلا مكرَّمين لا يظهر', () => {
    const t = dailySummaryText({
      ...base,
      activities: ['مسابقة الحفظ'],
      honors: [
        { title: 'تكريم المتميزات', count: 3 },
        { title: 'فارغ', count: 0 },
      ],
    });
    expect(t).toContain(
      '• الأنشطة: مسابقة الحفظ\n• التكريم: 3 طالبة (تكريم المتميزات)\nالمحفظة',
    );
    expect(t).not.toContain('فارغ');
  });

  it('كل صنف بسطر وعدد صفحاته دائماً: القراءة العربية والمراجعة والحفظ والتثبيت (D247)', () =>
    expect(dailySummaryText({ ...base, readingQuarters: 6, tathbeetQuarters: 8 })).toContain(
      '• صفحات القراءة العربية: 1.5 صفحة\n• صفحات المراجعة: 12.5 صفحة\n• صفحات الحفظ: 69 صفحة\n• صفحات التثبيت: 2 صفحة\n',
    ));

  it('بلا نجمات (*) ولا علامات تنسيق', () => {
    expect(dailySummaryText(base)).not.toContain('*');
    expect(dailySummaryText({ ...base, type: 'course' })).not.toContain('*');
  });

  it('حلقة بنين ومعلم', () => {
    const t = dailySummaryText({
      ...base,
      circleGender: 'm',
      teacherGender: 'm',
      teacher: 'أحمد',
    });
    expect(t).toContain('• عدد المسجلين: 52 طالب\n• عدد الحاضرين: 49 طالب');
    expect(t).toContain('\nالمحفظ: أحمد');
  });

  it('دورة بشكل رسالة المالك الثانية', () =>
    expect(
      dailySummaryText({
        ...base,
        type: 'course',
        date: '2026-11-18',
        circle: 'دورة أحكام عليا برواية حفص عن عاصم',
        enrolled: 15,
        present: 14,
        readingQuarters: 0,
        teacher: 'حنان أبو القمصان',
      }),
    ).toBe(
      [
        'السلام عليكم ورحمة الله وبركاته',
        'الإنجاز اليومي',
        'مركز فاطمة الزهراء أم الدرداء',
        'اليوم الأربعاء 11/18',
        'دورة أحكام عليا برواية حفص عن عاصم',
        'عدد المسجلات/15 طالبة',
        'عدد الحاضرات/14 طالبة',
        'مدرسة الدورة / حنان أبو القمصان',
        'مركز فاطمة الزهراء أم الدرداء',
      ].join('\n'),
    ));

  it('صفحات الكتاب في الدورة إن سُجّلت', () =>
    expect(
      dailySummaryText({ ...base, type: 'course', readingQuarters: 12 }),
    ).toContain('الصفحات المنجزة/3 صفحة'));

  it('الصفحات بمنزلتين', () => {
    expect(pagesOf(1.2)).toBe('0.3');
    expect(pagesOf(0)).toBe('0');
  });

  it('الدورة باسمها الفرعي في الرسالة (D224)', () => {
    const t = dailySummaryText({ ...base, type: 'course', circle: circleLabel('دورة القراءة العربية', 'الثامن أ') });
    expect(t.split('\n')).toContain('دورة القراءة العربية - الثامن أ');
  });
});
