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

  /// حضور دفعة بمعرّف عملية (الإعادة لا تكرر) وبالإصدار الذي قُرئ لكل طالب (`stale_version` إن غيّره غيرك).
  Future<Map<String, dynamic>> recordStudentAttendance(
    String circleId,
    List<({String studentId, String status, int? baseVersion, String? note})> items, {
    required String opId,
    DateTime? date,
  }) =>
      _rpc<Map<String, dynamic>>('record_student_attendance', {
        'p_circle': circleId,
        'p_items': [
          for (final i in items)
            {'student_id': i.studentId, 'status': i.status, 'base_version': ?i.baseVersion, 'note': ?i.note},
        ],
        'p_work_date': _date(date),
        'p_client_op_id': opId,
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

  // تقدم الطالب
  Future<Map<String, dynamic>> studentProgress(String studentId) =>
      _rpc<Map<String, dynamic>>('get_student_progress', {'p_student': studentId});

  /// صفحة من سجل الأعمال (الأحدث أولاً) بمؤشر.
  Future<Map<String, dynamic>> studentWork(String studentId, {String? cursor, int limit = 30}) =>
      _rpc<Map<String, dynamic>>('list_student_work', {'p_student': studentId, 'p_limit': limit, 'p_cursor': cursor});

  // الأجهزة (D135)
  Future<Map<String, dynamic>> registerDevice({
    required String platform,
    required String appVersion,
    required String publicKey,
    String? fcmToken,
  }) =>
      _rpc<Map<String, dynamic>>('register_device', {
        'p_platform': platform,
        'p_app_version': appVersion,
        'p_public_key': publicKey,
        'p_fcm_token': fcmToken,
      });

  Future<Map<String, dynamic>> heartbeat(String deviceId, {required String appVersion, int pendingOps = 0, DateTime? oldestPendingAt}) =>
      _rpc<Map<String, dynamic>>('device_heartbeat', {
        'p_device': deviceId,
        'p_app_version': appVersion,
        'p_pending_ops': pendingOps,
        'p_oldest_pending_at': oldestPendingAt?.toUtc().toIso8601String(),
      });

  /// لقطة القراءة دون اتصال (F2، ف-2): تضبط مرساة الجهاز للنافذة (ف-3)، فتُطلب بعد إرسال الطابور.
  Future<Map<String, dynamic>> offlineSnapshot(String? deviceId) =>
      _rpc<Map<String, dynamic>>('teacher_offline_snapshot', {'p_device': deviceId});

  Future<void> unregisterPush(String deviceId) => _rpc<Object?>('unregister_push', {'p_device': deviceId});

  // رصد الاختبارات
  Future<Map<String, dynamic>> examsToScore({String? cursor}) =>
      _rpc<Map<String, dynamic>>('my_exams_to_score', {'p_limit': 50, 'p_cursor': cursor});

  Future<Map<String, dynamic>> examSheet(String examId) =>
      _rpc<Map<String, dynamic>>('get_exam_scoring_sheet', {'p_exam': examId});

  Future<List<dynamic>> submitExamScores(String examId, List<Map<String, dynamic>> items) async =>
      (await _rpc<Object?>('submit_exam_scores', {'p_exam': examId, 'p_items': items}) as List?) ?? const [];

  // التقرير الشهري
  /// ينشئ مسودة تقرير الشهر للحلقة أو يحدّث أرقامها من الأعمال والحضور، ويعيد التقرير.
  Future<Map<String, dynamic>> buildMonthlyReport(String circleId, DateTime period) =>
      _rpc<Map<String, dynamic>>('build_monthly_report', {'p_circle': circleId, 'p_period': _date(period)});

  Future<Map<String, dynamic>> monthlyReport(String reportId) =>
      _rpc<Map<String, dynamic>>('get_monthly_report', {'p_report': reportId});

  Future<Object?> setMonthlyReportSummary(String reportId,
          {required String lessons, required int? meetings, required int? expectedVersion}) =>
      _rpc<Object?>('set_monthly_report_summary', {
        'p_report': reportId,
        'p_lessons': lessons,
        'p_meetings': meetings,
        'p_expected': expectedVersion,
      });

  Future<Object?> setMonthlyReportNote(String reportId, String studentId, String notes) =>
      _rpc<Object?>('set_monthly_report_note', {'p_report': reportId, 'p_student': studentId, 'p_notes': notes});

  // المحادثة
  Future<Map<String, dynamic>> conversation(String id) =>
      _rpc<Map<String, dynamic>>('get_conversation', {'p_conversation': id});

  Future<Object?> sendMessage(String conversationId, String body) =>
      _rpc<Object?>('send_message', {'p_conversation': conversationId, 'p_body': body});

  // التقارير
  Future<List<dynamic>> monthlyReports() async {
    final res = await _rpc<Object?>('list_monthly_reports');
    if (res is List) return res;
    if (res is Map && res['reports'] is List) return res['reports'] as List;
    return const [];
  }

  // الرئيسية والطلاب بتصميم Figma الثاني (D158): نفس أرقام الويب بطلب واحد لكل شاشة
  Future<Map<String, dynamic>> teacherAppHome() => _rpc<Map<String, dynamic>>('teacher_app_home');
  Future<List<dynamic>> teacherAppStudents() async => (await _rpc<Object?>('teacher_app_students') as List?) ?? const [];

  // ملخص الشهر لولي الأمر من رقم الأكاديمية (D157)
  Future<Map<String, dynamic>?> guardianMonthlyStatus(String studentId) =>
      _rpc<Map<String, dynamic>?>('guardian_monthly_status', {'p_student': studentId});
  Future<Map<String, dynamic>> queueGuardianMonthly(String studentId) =>
      _rpc<Map<String, dynamic>>('queue_guardian_monthly', {'p_student': studentId});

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
