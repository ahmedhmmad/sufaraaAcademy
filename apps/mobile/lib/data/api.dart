import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../core/errors.dart';

/// استدعاءات RPC الخاصة بالمعلم (مرجعها spec/51). كل خطأ يصل كـ [ApiError] برسالة من القاموس المشترك.
/// المنطق والصلاحيات في الخادم؛ التطبيق يعرض ويرسل فقط (M1).
class TeacherApi {
  TeacherApi(this._db);

  final SupabaseClient _db;
  static const _uuid = Uuid();

  /// معرّف عملية جديد (M2): يُولَّد مرة لكل إدخال ويُعاد كما هو عند إعادة المحاولة.
  static String newOpId() => _uuid.v4();

  Future<T> _rpc<T>(String fn, [Map<String, dynamic>? params]) async {
    try {
      final res = await _db.rpc(fn, params: params);
      return res as T;
    } catch (e) {
      throw ApiError.from(e);
    }
  }

  static String? _date(DateTime? d) =>
      d == null ? null : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  // الجلسة
  Future<Map<String, dynamic>> me() => _rpc<Map<String, dynamic>>('me');

  // يومي
  Future<Map<String, dynamic>> teacherDay([DateTime? date]) =>
      _rpc<Map<String, dynamic>>('list_teacher_day', {'p_date': _date(date)});

  Future<Map<String, dynamic>> recordTeacherAttendance(String opId, [DateTime? date]) =>
      _rpc<Map<String, dynamic>>('record_teacher_attendance', {'p_client_op_id': opId, 'p_work_date': _date(date)});

  // الحلقة اليوم
  Future<Map<String, dynamic>> circleDay(String circleId, [DateTime? date]) =>
      _rpc<Map<String, dynamic>>('list_circle_day', {'p_circle': circleId, 'p_work_date': _date(date)});

  Future<Map<String, dynamic>> recordStudentAttendance(
    String circleId,
    List<({String studentId, String status})> items, [
    DateTime? date,
  ]) =>
      _rpc<Map<String, dynamic>>('record_student_attendance', {
        'p_circle': circleId,
        'p_items': [
          for (final i in items) {'student_id': i.studentId, 'status': i.status},
        ],
        'p_work_date': _date(date),
      });

  // رصد الطالب. المقدار بالصفحات في الواجهة، ويُرسل بالأرباع (×4) كما 51 §3.
  Future<Map<String, dynamic>> createWork({
    required String studentId,
    required String circleId,
    required String kind,
    required double pages,
    required String opId,
    DateTime? date,
    int? startIdx,
    int? endIdx,
    String? note,
    String? fulfills,
  }) =>
      _rpc<Map<String, dynamic>>('create_work', {
        'p_student': studentId,
        'p_circle': circleId,
        'p_kind': kind,
        'p_quarters': pages * 4,
        'p_work_date': _date(date),
        'p_start_idx': startIdx,
        'p_end_idx': endIdx,
        'p_note': (note == null || note.trim().isEmpty) ? null : note.trim(),
        'p_fulfills': fulfills,
        'p_client_op_id': opId,
      });

  Future<Object?> voidWork(String workId, String reason, int expectedVersion) =>
      _rpc<Object?>('void_work', {'p_work': workId, 'p_reason': reason, 'p_expected_version': expectedVersion});

  Future<Object?> confirmJuzCompletion(String studentId) =>
      _rpc<Object?>('confirm_juz_completion', {'p_student': studentId});

  // التقارير
  Future<List<dynamic>> monthlyReports() async {
    final res = await _rpc<Object?>('list_monthly_reports');
    if (res is List) return res;
    if (res is Map && res['reports'] is List) return res['reports'] as List;
    return const [];
  }

  // الرسائل والإشعارات
  Future<List<dynamic>> conversations() async => (await _rpc<Object?>('list_conversations') as List?) ?? const [];
  Future<List<dynamic>> notifications() async =>
      (await _rpc<Object?>('my_notifications', {'p_limit': 50}) as List?) ?? const [];
  Future<int> unreadNotifications() async => ((await _rpc<Object?>('unread_notification_count')) as num?)?.toInt() ?? 0;
  Future<int> unreadMessages() async => ((await _rpc<Object?>('unread_message_count')) as num?)?.toInt() ?? 0;
  Future<void> markNotificationsRead() => _rpc<Object?>('mark_notifications_read', {'p_ids': null});
}

/// أنواع الأعمال (51 §4.3) بأسمائها في التصميم.
const workKinds = <String, String>{
  'new_memorization': 'حفظ جديد',
  'review': 'مراجعة',
  'new_assignment': 'واجب',
  'tathbeet': 'تثبيت',
  'reading': 'قراءة',
};

/// حالات حضور الطالب بأسمائها في التصميم.
const attendanceLabels = <String, String>{
  'present': 'حاضر',
  'late': 'متأخر',
  'absent': 'غائب',
  'excused': 'معذور',
};
