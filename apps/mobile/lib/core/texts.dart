// نصوص مشتركة مع الويب (D158، spec/65): كل دالة نقلٌ حرفي لنظيرتها في apps/web/lib، واختبار
// test/texts_test.dart يعيد أمثلة اختبارات الويب نفسها فيفشل إن اختلف النص.
import 'package:hijri/hijri_calendar.dart';

const _weekdays = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
const _months = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
const _hijriMonths = [
  'محرم', 'صفر', 'ربيع الأول', 'ربيع الآخر', 'جمادى الأولى', 'جمادى الآخرة', //
  'رجب', 'شعبان', 'رمضان', 'شوال', 'ذو القعدة', 'ذو الحجة',
];

/// يوم المركز YYYY-MM-DD تاريخاً بلا وقت ولا منطقة (لا يزيحه توقيت الجهاز)
DateTime _day(String iso) {
  final p = iso.substring(0, 10).split('-').map(int.parse).toList();
  return DateTime.utc(p[0], p[1], p[2]);
}

String weekdayName(String iso) => _weekdays[_day(iso).weekday - 1];

/// date-line.ts: «الأحد، 22 نوفمبر 2026م»
String gregorianDayLine(String iso) {
  final d = _day(iso);
  return '${weekdayName(iso)}، ${d.day} ${_months[d.month - 1]} ${d.year}م';
}

/// date-line.ts: «12 جمادى الآخرة 1448هـ» (أم القرى)
String hijriLine(String iso) {
  final d = _day(iso);
  final h = HijriCalendar.fromDate(DateTime(d.year, d.month, d.day, 12));
  return '${h.hDay} ${_hijriMonths[h.hMonth - 1]} ${h.hYear}هـ';
}

// honorific.ts: الأجزاء المركّبة جزء واحد
const _joinNext = {'عبد', 'أبو', 'ابو', 'أبي', 'ابي', 'ابن', 'بن', 'بنت', 'آل', 'ال'};
const _joinPrev = {'الدين', 'الله'};

List<String> nameParts(String full) {
  final words = full.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final parts = <String>[];
  for (var i = 0; i < words.length; i++) {
    var w = words[i];
    while (_joinNext.contains(w.split(' ').last) && i + 1 < words.length) {
      w = '$w ${words[++i]}';
    }
    if (_joinPrev.contains(w) && parts.isNotEmpty) {
      parts[parts.length - 1] = '${parts.last} $w';
    } else {
      parts.add(w);
    }
  }
  return parts;
}

/// honorific.ts: الاسم الأول والأخير
String shortName(String full) {
  final p = nameParts(full);
  return p.length <= 2 ? p.join(' ') : '${p.first} ${p.last}';
}

/// next-session.ts sessionLabel: «اليوم، 9:30 مساءً» · «غداً، 4:00 مساءً» · «الثلاثاء»
String sessionLabel({required int inDays, required String date, String? time}) {
  final day = inDays == 0 ? 'اليوم' : inDays == 1 ? 'غداً' : weekdayName(date);
  if (time == null || time.isEmpty) return day;
  final h = int.parse(time.substring(0, 2));
  return '$day، ${h % 12 == 0 ? 12 : h % 12}:${time.substring(3, 5)} ${h < 12 ? 'صباحاً' : 'مساءً'}';
}

/// daily-summary.ts pagesOf: الصفحات من الأرباع بمنزلتين على الأكثر
String pagesOf(num quarters) {
  final v = (quarters / 4 * 100).round() / 100;
  return v == v.truncateToDouble() ? v.toInt().toString() : v.toString();
}

class DailySummary {
  const DailySummary({
    required this.date,
    required this.type,
    required this.circle,
    required this.circleGender,
    required this.center,
    required this.teacher,
    required this.teacherGender,
    required this.enrolled,
    required this.present,
    required this.newQuarters,
    required this.reviewQuarters,
    required this.readingQuarters,
    this.activities = const [],
    this.honors = const [],
  });

  final String date;
  final String type;
  final String circle;
  final String circleGender;
  final String center;
  final String teacher;
  final String? teacherGender;
  final int enrolled;
  final int present;
  final num newQuarters;
  final num reviewQuarters;
  final num readingQuarters;
  final List<String> activities;
  final List<({String title, int count})> honors;

  /// من عنصر summaries في teacher_app_home
  factory DailySummary.fromJson(Map<String, dynamic> j, {required String date, required String teacher, String? teacherGender}) => DailySummary(
        date: date,
        type: j['type'] == 'course' ? 'course' : 'hifz',
        circle: j['circle'] as String? ?? '',
        circleGender: j['circle_gender'] as String? ?? 'mixed',
        center: j['center'] as String? ?? '',
        teacher: teacher,
        teacherGender: teacherGender,
        enrolled: (j['enrolled'] as num?)?.toInt() ?? 0,
        present: (j['present'] as num?)?.toInt() ?? 0,
        newQuarters: (j['new_quarters'] as num?) ?? 0,
        reviewQuarters: (j['review_quarters'] as num?) ?? 0,
        readingQuarters: (j['reading_quarters'] as num?) ?? 0,
        activities: [for (final a in (j['activities'] as List? ?? const [])) '$a'],
        honors: [
          for (final h in (j['honors'] as List? ?? const []).cast<Map<String, dynamic>>())
            (title: h['title'] as String? ?? '', count: (h['count'] as num?)?.toInt() ?? 0),
        ],
      );
}

/// daily-summary.ts dailySummaryText: رسالة «الإنجاز اليومي» لجروب المركز (D153)
String dailySummaryText(DailySummary s) {
  final f = s.circleGender == 'f';
  final unit = f ? 'طالبة' : 'طالب';
  final enrolledLabel = f ? 'عدد المسجلات' : 'عدد المسجلين';
  final presentLabel = f ? 'عدد الحاضرات' : 'عدد الحاضرين';
  final ymd = s.date.substring(0, 10).split('-');
  final honors = s.honors.where((h) => h.count > 0);

  if (s.type == 'course') {
    return [
      'السلام عليكم ورحمة الله وبركاته',
      'الإنجاز اليومي',
      s.center,
      'اليوم ${weekdayName(s.date)} ${int.parse(ymd[1])}/${int.parse(ymd[2])}',
      s.circle,
      '$enrolledLabel/${s.enrolled} $unit',
      '$presentLabel/${s.present} $unit',
      if (s.readingQuarters > 0) 'الصفحات المنجزة/${pagesOf(s.readingQuarters)} صفحة',
      if (s.activities.isNotEmpty) 'الأنشطة/${s.activities.join('، ')}',
      for (final h in honors) 'التكريم/${h.count} $unit (${h.title})',
      '${s.teacherGender == 'f' ? 'مدرسة الدورة' : 'مدرس الدورة'} / ${s.teacher}',
      s.center,
    ].join('\n');
  }

  return [
    '✨ ${weekdayName(s.date)} || ${ymd[2]}-${ymd[1]}-${ymd[0]}م',
    '👑 ${s.circle} 👑',
    '• $enrolledLabel: ${s.enrolled} $unit',
    '• $presentLabel: ${s.present} $unit',
    '• صفحات الحفظ: ${pagesOf(s.newQuarters)} صفحة',
    '• صفحات المراجعة: ${pagesOf(s.reviewQuarters)} صفحة',
    if (s.activities.isNotEmpty) '• الأنشطة: ${s.activities.join('، ')}',
    for (final h in honors) '• التكريم: ${h.count} $unit (${h.title})',
    '*${s.teacherGender == 'f' ? 'المحفظة' : 'المحفظ'}: ${s.teacher}',
    s.center,
    '✨✨✨✨✨✨✨✨✨',
  ].join('\n');
}
