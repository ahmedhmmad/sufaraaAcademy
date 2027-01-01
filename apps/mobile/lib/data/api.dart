import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../core/config.dart';
import '../core/profile_gate.dart';
import '../core/snapshot_delta.dart';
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
  /// [program]: أعمال برنامج واحد فقط، والترشيح في الخادم (spec/106)؛ null = كل البرامج
  Future<Map<String, dynamic>> studentWork(String studentId, {String? cursor, int limit = 30, String? program}) =>
      _rpc<Map<String, dynamic>>('list_student_work', {'p_student': studentId, 'p_limit': limit, 'p_cursor': cursor, 'p_program': ?program});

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

  Future<Map<String, dynamic>> heartbeat(String deviceId, {required String appVersion, int pendingOps = 0, DateTime? oldestPendingAt, String? fcmToken}) =>
      _rpc<Map<String, dynamic>>('device_heartbeat', {
        'p_device': deviceId,
        'p_app_version': appVersion,
        'p_pending_ops': pendingOps,
        'p_oldest_pending_at': oldestPendingAt?.toUtc().toIso8601String(),
        'p_fcm_token': ?fcmToken,
      });

  /// لقطة القراءة دون اتصال (F2، ف-2): تضبط مرساة الجهاز للنافذة (ف-3)، فتُطلب بعد إرسال الطابور.
  Future<Map<String,dynamic>> refreshSnapshot(String deviceId,Map<String,dynamic>? previous) async {
    final index=SnapshotIndex(previous);
    try {
      final delta=await _db.rpc('mobile_snapshot',params:{'p_device':deviceId,'p_known':index.stamps});
      final combined=index.combine(delta as Map<String,dynamic>);
      if(combined!=null)return combined;
    } on PostgrestException catch(e) {
      // Rolling upgrades: use the old method only when the RPC is missing.
      if(e.message=='device_revoked') rethrow;
      if(e.code!='PGRST202' && e.code!='42883')throw ApiError.from(e);
    }
    return offlineSnapshot(deviceId);
  }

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

  static List<Map<String, dynamic>> _rows(Object? v) => ((v as List?) ?? const []).cast<Map<String, dynamic>>();

  // الدورات (D296، spec/130): طلب الفتح، وطلاب الدورة، واختبارها
  Future<List<Map<String, dynamic>>> courseRequestOptions() async => _rows(await _rpc<Object?>('course_request_options'));
  Future<List<Map<String, dynamic>>> myCourseRequests() async => _rows(await _rpc<Object?>('my_course_requests'));
  /// حالات دورات المعلم (spec/116): «منتهية» لا يُضاف إليها
  Future<List<Map<String, dynamic>>> courseStates() async => _rows(await _rpc<Object?>('course_states'));
  Future<Map<String, dynamic>> courseRequest(String id) => _rpc<Map<String, dynamic>>('get_course_request', {'p_id': id});
  Future<Map<String, dynamic>> submitCourseRequest(Map<String, dynamic> args) => _rpc<Map<String, dynamic>>('submit_course_request', args);
  Future<Object?> cancelCourseRequest(String id) => _rpc<Object?>('cancel_course_request', {'p_id': id});

  Future<Map<String, dynamic>> courseCenterStudents(String circleId, String query) =>
      _rpc<Map<String, dynamic>>('course_center_students', {'p_circle': circleId, 'p_query': query.trim().isEmpty ? null : query.trim()});
  Future<Object?> enrollCourseStudents(String circleId, List<String> students) =>
      _rpc<Object?>('enroll_course_students', {'p_circle': circleId, 'p_students': students});
  Future<Object?> requestCourseJoin(String circleId, String studentId, String reason) =>
      _rpc<Object?>('request_course_join', {'p_circle': circleId, 'p_student': studentId, 'p_reason': reason});

  Future<List<Map<String, dynamic>>> myCourseExams() async => _rows(await _rpc<Object?>('my_course_exams'));
  Future<List<Map<String, dynamic>>> courseExamStaff(String circleId) async => _rows(await _rpc<Object?>('course_exam_staff', {'p_circle': circleId}));
  Future<Map<String, dynamic>> createCourseExam(Map<String, dynamic> args) => _rpc<Map<String, dynamic>>('create_course_exam', args);
  Future<Object?> setCourseExamItems(String examId, int version, List<Map<String, dynamic>>? items) =>
      _rpc<Object?>('set_course_exam_items', {'p_exam': examId, 'p_expected_version': version, 'p_items': items});
  Future<Object?> setCourseExamCommittee(String examId, int version, List<String> members, List<String> external) =>
      _rpc<Object?>('set_course_exam_committee', {'p_exam': examId, 'p_expected_version': version, 'p_committee': members, 'p_external': external});
  Future<Object?> setExamStatus(String examId, String status, int version) =>
      _rpc<Object?>('set_exam_status', {'p_exam': examId, 'p_status': status, 'p_expected_version': version});

  /// المختبَرون = المسجَّلون في الدورة الآن (من سُجّل بعد إنشاء الاختبار يدخل)
  Future<Object?> refreshCourseExamCandidates(String examId, String circleId, int version) async {
    final List<Map<String, dynamic>> rows;
    try {
      rows = await _db.from('enrollments').select('student_id').eq('circle_id', circleId).eq('status', 'active').limit(1000);
    } catch (e) {
      throw ApiError.from(e);
    }
    return _rpc<Object?>('set_exam_candidates', {
      'p_exam': examId,
      'p_candidates': {for (final r in rows) r['student_id'] as String}.toList(),
      'p_expected_version': version,
    });
  }

  // اختبار البرنامج بلجنة (spec/107): يحتاج اتصالاً
  /// الحلقة (بالبرامج) وطلابها المسجَّلون الآن ومعلمو مركزها لاختيار اللجنة.
  Future<Map<String, dynamic>> programExamOptions(String circleId) async {
    try {
      final circle = await _db.from('circles').select('id, name, center_id, programs, default_program').eq('id', circleId).single();
      final rows = await _db
          .from('enrollments')
          .select('student_id, program, students(profiles!students_profile_id_fkey(full_name))')
          .eq('circle_id', circleId)
          .eq('status', 'active')
          .limit(500);
      final teachers = await _rpc<Map<String, dynamic>>('exam_committee_teachers', {'p_circle': circleId});
      return {
        'circle': circle,
        'students': [
          for (final x in (rows as List).cast<Map<String, dynamic>>())
            {
              'student_id': x['student_id'],
              'program': x['program'] ?? '',
              'name': ((x['students'] as Map?)?['profiles'] as Map?)?['full_name'] ?? '—',
            },
        ],
        'teachers': teachers['teachers'] ?? const [],
      };
    } catch (e) {
      throw ApiError.from(e);
    }
  }

  Future<Map<String, dynamic>> createProgramExam({
    required String circleId,
    required String title,
    required List<Map<String, String>> candidates,
    required List<String> committee,
    required String examDate,
    required String opId,
  }) =>
      _rpc<Map<String, dynamic>>('create_program_exam', {
        'p_circle': circleId,
        'p_title': title,
        'p_candidates': candidates,
        'p_committee': committee,
        'p_exam_date': examDate,
        'p_client_op_id': opId,
      });

  /// إرسال كشف اختبار البرنامج إلى مشرف المركز (بعد رصد كل المختبَرين).
  Future<Map<String, dynamic>> submitProgramExam(String examId, int expectedVersion) =>
      _rpc<Map<String, dynamic>>('submit_program_exam', {'p_exam': examId, 'p_expected_version': expectedVersion});

  // التقرير الشهري
  /// ينشئ مسودة تقرير الشهر للحلقة أو يحدّث أرقامها من الأعمال والحضور، ويعيد التقرير.
  Future<Map<String, dynamic>> buildMonthlyReport(String circleId, DateTime period) =>
      _rpc<Map<String, dynamic>>('build_monthly_report', {'p_circle': circleId, 'p_period': _date(period)});

  Future<Map<String, dynamic>> monthlyReport(String reportId) =>
      _rpc<Map<String, dynamic>>('get_monthly_report', {'p_report': reportId});

  /// spec/141: إرسال التقرير إلى من يعتمده، فيُقفل على المعلم حتى يُعاد إليه
  Future<Object?> submitMonthlyReport(String reportId, int expectedVersion) =>
      _rpc<Object?>('submit_monthly_report', {'p_report': reportId, 'p_expected': expectedVersion});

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
  /// D243: تغيير حالة التسجيل مباشرة (عند الاتصال)
  Future<Map<String, dynamic>> setEnrollmentState(String enrollmentId, String state, String? pauseReason, String? expectedReturn, String reason) =>
      _rpc<Map<String, dynamic>>('set_enrollment_state', {
        'p_enrollment': enrollmentId,
        'p_state': state,
        'p_pause_reason': pauseReason,
        'p_expected_return': expectedReturn,
        'p_reason': reason,
      });
  Future<Map<String, dynamic>> teacherAppHome() => _rpc<Map<String, dynamic>>('teacher_app_home');
  Future<List<dynamic>> teacherAppStudents() async => (await _rpc<Object?>('teacher_app_students') as List?) ?? const [];

  // ملخص الشهر لولي الأمر من رقم الأكاديمية (D157)
  Future<Map<String, dynamic>?> guardianMonthlyStatus(String studentId) =>
      _rpc<Map<String, dynamic>?>('guardian_monthly_status', {'p_student': studentId});
  Future<Map<String, dynamic>> queueGuardianMonthly(String studentId) =>
      _rpc<Map<String, dynamic>>('queue_guardian_monthly', {'p_student': studentId});

  // الإنجاز اليومي لولي الأمر من شاشة التسجيل (D146، D185): حالة الحلقة ثم الإدراج بعد الحفظ
  Future<Map<String, dynamic>> guardianWaStatus(String circleId) =>
      _rpc<Map<String, dynamic>>('guardian_wa_status', {'p_circle': circleId});
  Future<Object?> queueGuardianSummary(String studentId, String circleId, String date) =>
      _rpc<Object?>('queue_guardian_summary', {'p_student': studentId, 'p_circle': circleId, 'p_work_date': date});

  // صفحة الطالب ونموذجه ونقله (D158 م-ب): نفس دوال الويب
  /// بداية الحفظ التالي من الخادم (D161): بعد آخر نطاق مسجَّل، أو بعد نطاق آخر تقرير مستورد
  /// ملاحظات الطالب في آخر 6 تقارير شهرية للحلقة، الأحدث أولاً (D106، كـ reportStarts في الويب): منها نطاق البداية المقترحة
  Future<List<String?>> reportNotes(String circleId, String studentId) async {
    try {
      final reports = (await _db.from('monthly_reports').select('id, period').eq('circle_id', circleId).order('period', ascending: false).limit(6))
          .cast<Map<String, dynamic>>();
      if (reports.isEmpty) return const [];
      final rows = (await _db
              .from('monthly_report_rows')
              .select('report_id, teacher_notes')
              .eq('student_id', studentId)
              .inFilter('report_id', [for (final r in reports) r['id']]))
          .cast<Map<String, dynamic>>();
      final byReport = {for (final r in rows) r['report_id']: r['teacher_notes'] as String?};
      return [for (final r in reports) if (byReport.containsKey(r['id'])) byReport[r['id']]];
    } catch (e) {
      throw ApiError.from(e);
    }
  }

  /// بداية الحفظ التالي من سجل برنامج الطالب فقط (spec/106)؛ بلا برنامج = تحفيظ
  Future<Map<String, dynamic>> nextWorkStart(String studentId, {String? program}) =>
      _rpc<Map<String, dynamic>>('next_work_start', {'p_student': studentId, 'p_program': program ?? 'hifz'});

  /// خريطة المصحف (D161): نسب الأجزاء من نطاقات الحفظ، والمحفوظ قبل الالتحاق وخيار عرضه
  Future<Map<String, dynamic>> studentQuranMap(String studentId) =>
      _rpc<Map<String, dynamic>>('student_quran_map', {'p_student': studentId});

  Future<Map<String, dynamic>> teacherAppStudent(String studentId) =>
      _rpc<Map<String, dynamic>>('teacher_app_student', {'p_student': studentId});
  Future<Map<String, dynamic>> formOptions() => _rpc<Map<String, dynamic>>('teacher_app_form_options');

  Future<Object?> teacherSaveStudent(Map<String, dynamic> params) => _rpc<Object?>('teacher_save_student', params);
  /// الحفظ والاتجاه (D173): الاتجاه والبداية وآخر موضع، بلا قفل، بصلاحية students.edit_progress؛ null يُبقي القائم
  Future<Object?> saveStudentProgress(String studentId, {String? direction, int? startJuz, int? lastIdx}) => _rpc<Object?>(
      'save_student_progress', {'p_student': studentId, 'p_direction': direction, 'p_start_juz': startJuz, 'p_last_idx': lastIdx});
  Future<Object?> setStudentStartJuz(String studentId, int juz, String direction) =>
      _rpc<Object?>('set_student_start_juz', {'p_student': studentId, 'p_juz': juz, 'p_direction': direction});
  Future<Object?> enrollStudent(String studentId, String circleId, String? program) =>
      _rpc<Object?>('enroll_student', {'p_student': studentId, 'p_circle': circleId, 'p_client_op_id': newOpId(), 'p_program': program});

  /// D300: طلب نقل طالب مركز آخر إلى حلقة التحفيظ
  Future<Object?> requestHifzTransferIn(String circleId, String studentId, String? program, String reason) =>
      _rpc<Object?>('request_hifz_transfer_in', {'p_circle': circleId, 'p_student': studentId, 'p_program': program, 'p_reason': reason});

  /// D186: مراكز المعلم التي يفتتح فيها حلقة تحفيظ وبرامج الكتالوج لكلٍّ منها ([] = لا صلاحية circles.teacher_open)
  Future<List<Map<String, dynamic>>> openCircleOptions() async =>
      ((await _rpc<Object?>('teacher_open_circle_options') as List?) ?? const []).cast<Map<String, dynamic>>();

  /// D186: افتتاح حلقة تحفيظ يكون المعلم معلمها الرئيسي؛ المعاملات من openCircleArgs (core/open_circle.dart)
  Future<Map<String, dynamic>> openCircle(Map<String, dynamic> args) => _rpc<Map<String, dynamic>>('teacher_open_circle', args);

  /// D186: طالب مركز المعلم غير المسجَّل برقم الهوية (البصمة في خادم التطبيق، D82)
  Future<Map<String, dynamic>> findStudent(String circleId, String nationalId) =>
      _http('POST', '/circles/$circleId/find-student', {'national_id': nationalId});

  Future<List<dynamic>> transferDestinations(String enrollmentId) async =>
      (await _rpc<Object?>('transfer_destinations', {'p_enrollment': enrollmentId}) as List?) ?? const [];
  Future<Map<String, dynamic>> requestTransfer(String enrollmentId, String toCircle, String? program, String reason) =>
      _rpc<Map<String, dynamic>>('request_student_transfer', {'p_enrollment': enrollmentId, 'p_to_circle': toCircle, 'p_program': program, 'p_reason': reason});
  Future<List<Map<String, dynamic>>> myTransferRequests() async => _rows(await _rpc<Object?>('my_transfer_requests'));
  Future<Object?> cancelTransfer(String id) => _rpc<Object?>('cancel_transfer_request', {'p_id': id});

  /// مسارات خادم التطبيق نفسها التي يستعملها الويب (Admin API وتشفير رقم الهوية)، بتوكن الجلسة
  Future<Map<String, dynamic>> _http(String method, String path, Map<String, dynamic> body) async {
    final session = _db.auth.currentSession;
    if (session == null) throw ApiError('unauthenticated');
    if (session.isExpired) await _db.auth.refreshSession();
    final http.Response res;
    try {
      final req = http.Request(method, Uri.parse('$apiBase/api/v1$path'))
        ..headers.addAll({
          'content-type': 'application/json',
          'authorization': 'Bearer ${_db.auth.currentSession!.accessToken}',
          'idempotency-key': newOpId(),
        })
        ..body = jsonEncode(body);
      res = await http.Response.fromStream(await req.send().timeout(const Duration(seconds: 30)));
    } catch (_) {
      throw ApiError('network');
    }
    Map<String, dynamic> json = const {};
    try {
      json = (jsonDecode(res.body) as Map).cast<String, dynamic>();
    } catch (_) {}
    if (res.statusCode >= 200 && res.statusCode < 300) return json;
    final details = (json['details'] as Map?)?.cast<String, dynamic>();
    final code = json['code'] as String? ?? 'internal';
    // Admin API: details.reason = "forbidden:<صلاحية>"
    final reason = details?['reason'] as String?;
    if (code == 'forbidden' && reason != null && reason.startsWith('forbidden:')) {
      throw ApiError(code, details: {...details!, 'permission': reason.substring(10)});
    }
    throw ApiError(ErrorDictionary.instance.codes.containsKey(code) ? code : 'internal', reason: reason, details: details);
  }

  /// إنشاء حساب طالب في حلقة المعلم (كـ adminApi('/users') في الويب)؛ يعيد student_id وكلمة المرور المؤقتة
  Future<Map<String, dynamic>> createStudentAccount({required String fullName, required String centerId, required String circleId, required String username, required String gender}) =>
      _http('POST', '/users', {'kind': 'student', 'full_name': fullName, 'center_id': centerId, 'circle_id': circleId, 'username': username, 'gender': gender});

  /// تغيير كلمة المرور الإلزامي (كصفحة الويب): الخادم يتحقق من الحالية ويُبطل الجلسات، فيُعاد الدخول بالجديدة
  Future<Map<String, dynamic>> changePassword(String current, String next) =>
      _http('POST', '/me/password', {'current_password': current, 'new_password': next});

  /// رقم الهوية يُشفَّر في خادم التطبيق (D82)؛ null يمسح
  Future<Map<String, dynamic>> saveNationalId(String id, String? value, {bool switchLogin = false}) =>
      _http('PUT', '/people/$id/national-id', {'national_id': value, if (switchLogin) 'switch_login': true});

  // المراسلات والكتب والتوقيع (D158 م-ج): نفس دوال الويب
  Future<List<dynamic>> messageRecipients(String q) async =>
      (await _rpc<Object?>('list_message_recipients', {'p_q': q, 'p_limit': 20}) as List?) ?? const [];
  Future<Map<String, dynamic>> startConversation(List<String> recipients, String? subject, String body) =>
      _rpc<Map<String, dynamic>>('start_conversation', {'p_recipients': recipients, 'p_subject': subject, 'p_body': body});

  Future<Map<String, dynamic>> lettersCounts() => _rpc<Map<String, dynamic>>('letters_counts', {'p_group': 'letters'});
  Future<Map<String, dynamic>> lettersPage(String tab, {String? q, int offset = 0}) =>
      _rpc<Map<String, dynamic>>('letters_page', {'p_group': 'letters', 'p_tab': tab, 'p_q': q, 'p_limit': 20, 'p_offset': offset});
  Future<Map<String, dynamic>?> getLetter(String id) => _rpc<Map<String, dynamic>?>('get_letter', {'p_id': id});
  Future<Object?> letterViewPing(String id, int seconds, bool reachedEnd) =>
      _rpc<Object?>('letter_view_ping', {'p_id': id, 'p_seconds': seconds, 'p_reached_end': reachedEnd, 'p_pages': null});
  Future<Map<String, dynamic>> acknowledgeLetter(String id) => _rpc<Map<String, dynamic>>('acknowledge_letter', {'p_id': id});
  Future<List<dynamic>> letterSignerOptions() async => (await _rpc<Object?>('letter_signer_options') as List?) ?? const [];
  Future<List<dynamic>> letterRecipientOptions() async => (await _rpc<Object?>('letter_recipient_options') as List?) ?? const [];
  Future<Map<String, dynamic>> saveLetter(Map<String, dynamic> params) => _rpc<Map<String, dynamic>>('save_letter', params);
  Future<Object?> signLetter(String id) => _rpc<Object?>('sign_letter', {'p_id': id});
  Future<Object?> deleteLetter(String id) => _rpc<Object?>('delete_letter', {'p_id': id});
  Future<Map<String, dynamic>> sendLetter(String id, List<String> users) =>
      _rpc<Map<String, dynamic>>('send_letter', {'p_id': id, 'p_centers': <String>[], 'p_management': false, 'p_users': users});
  Future<Map<String, dynamic>> mySignature() => _rpc<Map<String, dynamic>>('my_signature');

  /// طلب بتوكن الجلسة إلى خادم التطبيق؛ يعيد الاستجابة كما هي (للملفات والنماذج متعددة الأجزاء)
  Future<http.Response> _send(http.BaseRequest req) async {
    final session = _db.auth.currentSession;
    if (session == null) throw ApiError('unauthenticated');
    // توكن باقٍ لدقائق على الأقل: متصفح PDF في الخادم يفتح الصفحة به ولا يملك توكن تجديد
    final exp = session.expiresAt;
    if (session.isExpired || (exp != null && exp * 1000 - DateTime.now().millisecondsSinceEpoch < 5 * 60 * 1000)) {
      await _db.auth.refreshSession();
    }
    req.headers['authorization'] = 'Bearer ${_db.auth.currentSession!.accessToken}';
    req.headers.addAll(sessionRoleHeaders); // D185 (7)
    try {
      return await http.Response.fromStream(await req.send().timeout(const Duration(seconds: 90)));
    } catch (_) {
      throw ApiError('network');
    }
  }

  /// رسالة الخطأ العربية من استجابة مسارات الكتب والتوقيع ({code, message_ar})
  ApiError _routeError(http.Response res) {
    final e = parseRouteError(res);
    // D296: من لم يحدّث بياناته تُفتح له شاشة «بياناتي» مباشرة (الموقع يمنع تقاريره حتى يحدّثها، D277)
    final uid = _db.auth.currentUser?.id;
    if (e.reason == 'teacher_profile_pending' && uid != null) unawaited(setProfilePending(uid, true));
    return e;
  }

  static ApiError parseRouteError(http.Response res) {
    try {
      final j = (jsonDecode(utf8.decode(res.bodyBytes)) as Map).cast<String, dynamic>();
      final reason = (j['details'] as Map?)?['reason'] as String?;
      if (j['message_ar'] is String) return ApiError('${j['code'] ?? 'internal'}', reason: reason, text: j['message_ar'] as String);
      final code = j['code'] as String? ?? 'internal';
      return ApiError(ErrorDictionary.instance.codes.containsKey(code) ? code : 'internal');
    } catch (_) {
      return ApiError(res.statusCode == 401 ? 'unauthenticated' : 'internal');
    }
  }

  /// إصدار الكتاب: الرقم والتاريخ والرسم والختم على الخادم (كزر «إصدار PDF مختوم» في الويب)
  Future<void> issueLetter(String id) async {
    final res = await _send(http.Request('POST', Uri.parse('$apiBase/api/v1/letters/$id/issue')));
    if (res.statusCode != 200) throw _routeError(res);
  }

  /// ملف PDF الكتاب الصادر (ويُسجَّل اطلاع المستلم كما في الويب)
  Future<Uint8List> letterPdf(String id) async {
    final res = await _send(http.Request('GET', Uri.parse('$apiBase/api/v1/letters/$id/pdf')));
    if (res.statusCode != 200) throw _routeError(res);
    return res.bodyBytes;
  }

  /// «بياناتي» (D277): ما يعدّله المعلم من ملفه، بدوال الموقع نفسها
  Future<Map<String, dynamic>> myProfile() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) throw ApiError('unauthenticated');
    try {
      final r = await Future.wait<Object?>([
        _db.from('profiles').select('full_name, phone, birth_date').eq('id', uid).single(),
        _db.rpc('get_staff_details', params: {'p_user': uid}),
        _db.rpc('get_staff_cv', params: {'p_user': uid}),
      ]);
      return {'profile': r[0], 'details': r[1], 'cv': r[2]};
    } catch (e) {
      throw ApiError.from(e);
    }
  }

  Future<Object?> saveMyProfile(Map<String, dynamic> args) => _rpc<Object?>('save_my_staff_details', args);

  /// السيرة الذاتية؛ يعيد اسم الملف كما حُفظ
  Future<String> uploadMyCv(Uint8List bytes, String name) async {
    final res = await _send(http.MultipartRequest('POST', Uri.parse('$apiBase/api/v1/me/cv'))..files.add(http.MultipartFile.fromBytes('file', bytes, filename: name)));
    if (res.statusCode == 413) throw ApiError('validation_failed', text: 'الملف أكبر من المسموح (5 ميجابايت). صغّره ثم ارفعه');
    if (res.statusCode != 201) throw _routeError(res);
    return (jsonDecode(utf8.decode(res.bodyBytes)) as Map)['name'] as String? ?? name;
  }

  Future<void> deleteMyCv() async {
    final res = await _send(http.Request('DELETE', Uri.parse('$apiBase/api/v1/me/cv')));
    if (res.statusCode != 200) throw _routeError(res);
  }

  /// «توقيعي» (D126، spec/44): صورة PNG بكلمة المرور، أو حذفه بكلمة المرور
  Future<void> saveSignature(Uint8List png, String password) async {
    final req = http.MultipartRequest('POST', Uri.parse('$apiBase/api/v1/me/signature'))
      ..fields['password'] = password
      ..files.add(http.MultipartFile.fromBytes('file', png, filename: 'signature.png', contentType: MediaType('image', 'png')));
    final res = await _send(req);
    if (res.statusCode != 200) throw _routeError(res);
  }

  Future<void> deleteSignature(String password) async {
    final req = http.Request('DELETE', Uri.parse('$apiBase/api/v1/me/signature'))
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({'password': password});
    final res = await _send(req);
    if (res.statusCode != 200) throw _routeError(res);
  }

  Future<Uint8List?> mySignatureImage() async {
    final res = await _send(http.Request('GET', Uri.parse('$apiBase/api/v1/me/signature')));
    return res.statusCode == 200 ? res.bodyBytes : null;
  }

  // التقارير الجدولية والطلبيات (D158 م-د)
  /// وصف التقرير (الجدول نفسه الذي يصدّره الويب) من خادم التطبيق
  Future<Map<String, dynamic>> reportTable(String key, Map<String, String> params) async {
    final res = await _send(http.Request('GET', Uri.parse('$apiBase/api/v1/report-table/$key').replace(queryParameters: params)));
    if (res.statusCode != 200) throw _routeError(res);
    return (jsonDecode(utf8.decode(res.bodyBytes)) as Map).cast<String, dynamic>();
  }

  /// ملف التقرير: Excel من المحمّل نفسه، أو PDF على ورق الأكاديمية من صفحة الطباعة نفسها (/api/v1/pdf)
  Future<Uint8List> reportFile(String key, Map<String, String> params, {required bool pdf}) async {
    final uri = pdf
        ? Uri.parse('$apiBase/api/v1/pdf').replace(queryParameters: {
            'path': Uri(path: '/table-print/$key', queryParameters: params.isEmpty ? null : params).toString(),
          })
        : Uri.parse('$apiBase/api/v1/report-table/$key').replace(queryParameters: {...params, 'format': 'xlsx'});
    final res = await _send(http.Request('GET', uri));
    if (res.statusCode != 200) throw _routeError(res);
    return res.bodyBytes;
  }


  // التقرير الشهري في التطبيق كالويب (D162): أنشطة الشهر، وهل للمستخدم تصدير الحلقة، وملف PDF أو Excel
  Future<List<dynamic>> circleMonthActivities(String circleId, String period) async =>
      (await _rpc<Object?>('circle_month_activities', {'p_circle': circleId, 'p_period': period})) as List? ?? const [];

  Future<bool> canExportCircle(String circleId) async {
    final res = await _rpc<Object?>('list_exportable_circles');
    return ((res as List?) ?? const []).any((c) => (c as Map)['id'] == circleId);
  }

  Future<Uint8List> monthlyReportFile(String circleId, String month, {required bool pdf}) async {
    final uri = pdf
        ? Uri.parse('$apiBase/api/v1/pdf').replace(queryParameters: {'path': '/report-print/$circleId?m=$month'})
        : Uri.parse('$apiBase/api/v1/monthly-excel/$circleId').replace(queryParameters: {'m': month});
    final res = await _send(http.Request('GET', uri));
    if (res.statusCode != 200) throw _routeError(res);
    return res.bodyBytes;
  }

  /// لوحة الأوائل (D104، D163): الأكثر اجتهاداً وتسميعاً وحفظاً كالويب، بصلاحية stats.read في الخادم
  /// D165: المعلم لوحته لحلقته (الخادم يرجع حلقاته في circles والمختارة في circle)
  Future<Map<String, dynamic>> leaderboard(String from, String to, {String? program, String? circle}) =>
      _rpc<Map<String, dynamic>>('get_leaderboard', {'p_from': from, 'p_to': to, 'p_center': null, 'p_program': program, 'p_circle': circle});

  Future<List<Map<String, dynamic>>> hifzPrograms() async {
    try {
      final rows = await _db.from('hifz_programs').select('code, name, active').isFilter('course_program_id', null).order('position');
      return (rows as List).cast<Map<String, dynamic>>();
    } catch (e) {
      throw ApiError.from(e);
    }
  }
  /// طلبياتي (RLS: صاحب الطلب يرى طلباته)
  Future<List<Map<String, dynamic>>> myRequests() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) throw ApiError('unauthenticated');
    try {
      final rows = await _db
          .from('requests')
          .select('id, number, title, status, priority, created_at, estimated_total, approved_total, decision_note, center_id')
          .eq('requester_id', uid)
          .order('created_at', ascending: false)
          .limit(100);
      return rows.cast<Map<String, dynamic>>();
    } catch (e) {
      throw ApiError.from(e);
    }
  }

  Future<Map<String, dynamic>> requestDetail(String id) async {
    try {
      final req = await _db.from('requests').select().eq('id', id).maybeSingle();
      if (req == null) throw ApiError('not_found');
      final items = await _db.from('request_items').select().eq('request_id', id).order('position');
      final events = await _db.from('request_events').select('action, note, created_at').eq('request_id', id).order('created_at');
      return {'request': req, 'items': items, 'events': events};
    } catch (e) {
      throw ApiError.from(e);
    }
  }

  Future<List<Map<String, dynamic>>> requestTypes() async {
    try {
      return (await _db.from('request_types').select('id, name').eq('active', true).order('name')).cast<Map<String, dynamic>>();
    } catch (e) {
      throw ApiError.from(e);
    }
  }

  Future<List<Map<String, dynamic>>> centersByIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    try {
      return (await _db.from('centers').select('id, name').inFilter('id', ids).order('name')).cast<Map<String, dynamic>>();
    } catch (e) {
      throw ApiError.from(e);
    }
  }

  Future<Map<String, dynamic>> createRequest(Map<String, dynamic> params) => _rpc<Map<String, dynamic>>('create_request', params);
  Future<Object?> saveRequest(Map<String, dynamic> params) => _rpc<Object?>('save_request', params);
  Future<Object?> setRequestDepartment(String id, String? department) =>
      _rpc<Object?>('set_request_department', {'p_id': id, 'p_department': department});
  Future<Object?> cancelRequest(String id) => _rpc<Object?>('cancel_request', {'p_id': id});

  // الرسائل والإشعارات
  Future<List<dynamic>> conversations() async => (await _rpc<Object?>('list_conversations') as List?) ?? const [];
  Future<List<dynamic>> notifications() async =>
      (await _rpc<Object?>('my_notifications', {'p_limit': 50}) as List?) ?? const [];
  Future<int> unreadNotifications() async => ((await _rpc<Object?>('unread_notification_count')) as num?)?.toInt() ?? 0;
  Future<int> unreadMessages() async => ((await _rpc<Object?>('unread_message_count')) as num?)?.toInt() ?? 0;
  Future<void> markNotificationsRead() => _rpc<Object?>('mark_notifications_read', {'p_ids': null});
  Future<Map<String, dynamic>> openNotification(String id) =>
      _rpc<Map<String, dynamic>>('open_mobile_notification', {'p_id': id});
  Future<void> markNotificationRead(String id) => _rpc<Object?>('mark_notifications_read', {'p_ids': [id]});
}

/// أنواع الأعمال (51 §4.3) بأسمائها في التصميم.
const workKinds = <String, String>{
  'new_memorization': 'حفظ جديد',
  'review': 'مراجعة',
  'new_assignment': 'واجب',
  'tathbeet': 'تثبيت',
  'reading': 'قراءة',
};

/// حالات حضور الطالب: حاضر وغائب فقط (D185؛ المتأخر والمعذور القديمان حُوِّلا إلى حاضر).
const attendanceLabels = <String, String>{
  'present': 'حاضر',
  'absent': 'غائب',
};
