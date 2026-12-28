/// أسبوع الدورة (spec/115، D296): نقل لدوال apps/web/lib/course-week.ts.
/// حاضر = كل لقاءات الأسبوع، وغائب = لا لقاء، وجزئي = حضر بعضها ([attended] من عدد اللقاءات).
typedef WeekMark = ({String status, int attended});
typedef WeekCounts = ({int present, int absent});

const weekStatuses = {'present': 'حاضر', 'partial': 'جزئي', 'absent': 'غائب'};

/// حالة الطالب من عددي الحضور والغياب المحفوظين، أو null إن لم يُسجَّل.
WeekMark? markOf(Map? weekly) {
  if (weekly == null) return null;
  final p = (weekly['days_present'] as num?)?.toInt() ?? 0;
  final a = (weekly['days_absent'] as num?)?.toInt() ?? 0;
  if (p + a == 0) return null;
  if (a == 0) return (status: 'present', attended: 0);
  if (p == 0) return (status: 'absent', attended: 0);
  return (status: 'partial', attended: p);
}

/// عددا الحضور والغياب للحفظ؛ null إن لم يُحدَّد الطالب، أو لم يعد الجزئي ممكناً بعدد اللقاءات.
WeekCounts? countsOf(WeekMark? m, int? sessions) {
  if (m == null || sessions == null || sessions < 1 || sessions > 7) return null;
  if (m.status == 'present') return (present: sessions, absent: 0);
  if (m.status == 'absent') return (present: 0, absent: sessions);
  if (m.attended < 1 || m.attended >= sessions) return null;
  return (present: m.attended, absent: sessions - m.attended);
}

/// أول خطأ يمنع حفظ الأسبوع، أو null. [remaining] أسماء من لم يُحدَّد حضورهم.
String? courseWeekError({required String lessons, required int? sessions, required List<String> remaining}) {
  if (lessons.trim().isEmpty) return 'اكتب الدروس المنجزة خلال الأسبوع';
  if (sessions == null || sessions < 1 || sessions > 7) return 'عدد لقاءات الأسبوع من 1 إلى 7';
  if (remaining.isNotEmpty) {
    final more = remaining.length - 3;
    return 'حدّد حضور: ${remaining.take(3).join('، ')}${more > 0 ? ' و$more غيرهم' : ''}';
  }
  return null;
}
