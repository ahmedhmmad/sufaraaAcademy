// أمثلة اختبارات الويب نفسها (date-line، next-session، daily-summary، honorific): النص واحد في التطبيقين (D158)
import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/texts.dart';

void main() {
  test('سطر التاريخ (D151)', () {
    expect(gregorianDayLine('2026-11-22'), 'الأحد، 22 نوفمبر 2026م');
    expect(hijriLine('2026-11-22'), '12 جمادى الآخرة 1448هـ');
    expect(gregorianDayLine('2027-01-01'), 'الجمعة، 1 يناير 2027م');
  });

  test('الاسم الأول والأخير', () {
    expect(shortName('إسلام جهاد عيسى عمر'), 'إسلام عمر');
    expect(shortName('عبد الله محمد أبو زعنونة'), 'عبد الله أبو زعنونة');
  });

  test('موعد الحلقة القادمة', () {
    expect(sessionLabel(inDays: 0, date: '2026-11-22', time: '21:30'), 'اليوم، 9:30 مساءً');
    expect(sessionLabel(inDays: 1, date: '2026-11-23', time: '08:15'), 'غداً، 8:15 صباحاً');
    expect(sessionLabel(inDays: 2, date: '2026-11-24'), 'الثلاثاء');
    expect(sessionLabel(inDays: 0, date: '2026-11-22', time: '12:05'), 'اليوم، 12:05 مساءً');
  });

  const base = DailySummary(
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
  );

  test('رسالة الإنجاز اليومي لحلقة تحفيظ (D153)', () {
    expect(
      dailySummaryText(base),
      [
        '✨ السبت || 21-11-2026م',
        '👑 حلقة تاج الوقار 👑',
        '• عدد المسجلات: 52 طالبة',
        '• عدد الحاضرات: 49 طالبة',
        '• صفحات الحفظ: 69 صفحة',
        '• صفحات المراجعة: 12.5 صفحة',
        '*المحفظة: رنا حاتم بلاطة',
        'مركز فاطمة الزهراء أم الدرداء',
        '✨✨✨✨✨✨✨✨✨',
      ].join('\n'),
    );
  });

  test('الأنشطة والتكريم، والتكريم بلا مكرَّمين لا يظهر', () {
    final t = dailySummaryText(DailySummary.fromJson({
      'type': 'hifz',
      'circle': 'حلقة تاج الوقار',
      'circle_gender': 'f',
      'center': 'مركز',
      'enrolled': 52,
      'present': 49,
      'new_quarters': 276,
      'review_quarters': 50,
      'activities': ['مسابقة الحفظ'],
      'honors': [
        {'title': 'تكريم المتميزات', 'count': 3},
        {'title': 'فارغ', 'count': 0},
      ],
    }, date: '2026-11-21', teacher: 'رنا', teacherGender: 'f'));
    expect(t, contains('• الأنشطة: مسابقة الحفظ\n• التكريم: 3 طالبة (تكريم المتميزات)\n*المحفظة'));
    expect(t, isNot(contains('فارغ')));
  });

  test('رسالة الدورة', () {
    final t = dailySummaryText(DailySummary(
      date: '2026-11-18',
      type: 'course',
      circle: 'دورة أحكام عليا برواية حفص عن عاصم',
      circleGender: 'f',
      center: 'مركز فاطمة الزهراء أم الدرداء',
      teacher: 'حنان أبو القمصان',
      teacherGender: 'f',
      enrolled: 15,
      present: 14,
      newQuarters: 0,
      reviewQuarters: 0,
      readingQuarters: 0,
    ));
    expect(
      t,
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
    );
  });

  test('الصفحات بمنزلتين', () {
    expect(pagesOf(1.2), '0.3');
    expect(pagesOf(0), '0');
    expect(pagesOf(276), '69');
  });
}
