import 'open_circle.dart' show weekdaysOrdered;

// spec/125، D296: طلب فتح دورة من التطبيق، بقواعد apps/web/lib/course-request.ts نفسها.

/// مراكز تصلح للطلب: لها برنامج دورة مسموح ومشرف يعتمد
List<Map<String, dynamic>> usableCenters(List<Map<String, dynamic>> centers) =>
    centers.where((c) => c['has_supervisor'] == true && ((c['programs'] as List?) ?? const []).isNotEmpty).toList();

/// سبب تعذّر الطلب إن لم يصلح أي مركز
String? courseRequestBlock(List<Map<String, dynamic>> centers) {
  if (usableCenters(centers).isNotEmpty) return null;
  return centers.any((c) => ((c['programs'] as List?) ?? const []).isNotEmpty)
      ? 'ليس لمركزك مشرف يعتمد الطلب. راجع إدارة الأكاديمية لتعيين مشرف.'
      : 'لم يُسمح لمركزك بأي برنامج دورة بعد. راجع إدارة الأكاديمية أو قسم الدورات.';
}

const courseRequestStatus = {
  'pending': 'بانتظار الاعتماد',
  'returned': 'معاد للتعديل',
  'rejected': 'مرفوض',
  'approved': 'معتمد',
  'cancelled': 'ملغى',
};

const courseRequestActions = {'approve': 'اعتمد', 'reject': 'رفض', 'return': 'أعاد للتعديل'};
const circleGenders = {'mixed': 'مختلطة', 'm': 'ذكور', 'f': 'إناث'};

String hm(String t) => t.length >= 5 ? t.substring(0, 5) : t;

/// في سطر عربي: «من 16:00 إلى 18:00» (CLAUDE.md)
String timeRange(String start, String end) => 'من ${hm(start)} إلى ${hm(end)}';

String weekdayNames(Iterable<num> days) => [for (final (iso, label) in weekdaysOrdered) if (days.map((d) => d.toInt()).contains(iso)) label].join('، ');

/// معاملات submit_course_request، أو أسماء الحقول الناقصة أو الخاطئة للعرض. الأوقات «HH:mm» والتواريخ «YYYY-MM-DD».
({Map<String, dynamic>? args, List<String> fields}) courseRequestArgs({
  required String? center,
  required String? program,
  required String name,
  required String students,
  required String? startDate,
  required String? endDate,
  required Iterable<int> weekdays,
  required String? startTime,
  required String? endTime,
  required String gender,
  required String deliveryMode,
  required String location,
  required String meetingLink,
  required String opId,
  String? requestId,
}) {
  final bad = <String>[];
  final n = name.trim();
  final count = int.tryParse(students.trim());
  final link = meetingLink.trim();
  if (center == null) bad.add('المركز');
  if (program == null) bad.add('اسم الدورة');
  if (n.length == 1) bad.add('اسم الدورة في المركز');
  if (count == null || count < 1 || count > 500) bad.add('عدد الطلاب');
  if (startDate == null) bad.add('تاريخ البداية');
  if (endDate == null || (startDate != null && endDate.compareTo(startDate) < 0)) bad.add('تاريخ النهاية');
  if (weekdays.isEmpty) bad.add('أيام الدورة');
  if (startTime == null) bad.add('من الساعة');
  if (endTime == null || (startTime != null && endTime.compareTo(startTime) <= 0)) bad.add('إلى الساعة');
  if (link.isNotEmpty && !RegExp(r'^https?://\S+$', caseSensitive: false).hasMatch(link)) bad.add('رابط اللقاء');
  if (bad.isNotEmpty) return (args: null, fields: bad);
  return (
    args: {
      'p_id': requestId,
      'p_center': center,
      'p_program': program,
      'p_name': n.isEmpty ? null : n,
      'p_expected_students': count,
      'p_start_date': startDate,
      'p_end_date': endDate,
      'p_weekdays': weekdays.toSet().toList()..sort(),
      'p_start_time': startTime,
      'p_end_time': endTime,
      'p_gender': gender,
      'p_delivery_mode': deliveryMode,
      'p_location': location.trim().isEmpty ? null : location.trim(),
      'p_meeting_link': link.isEmpty ? null : link,
      'p_client_op_id': requestId == null ? opId : null,
    },
    fields: const <String>[],
  );
}
