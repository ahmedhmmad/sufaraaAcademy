import 'dart:convert';

/// عملية في طابور الجهاز (07 §1، spec/53 §2.1). لا تُزال إلا بإيصال من الخادم أو بقرار المستخدم بعد عرضها.
class OutboxOp {
  OutboxOp({
    required this.seq,
    required this.opId,
    required this.opType,
    required this.payload,
    required this.status,
    required this.createdAt,
    this.circleId,
    this.workDate,
    this.attempts = 0,
    this.nextAttemptAt,
    this.lastError,
    this.result,
    this.appliedAt,
  });

  final int seq;
  final String opId;
  final String opType;
  final Map<String, dynamic> payload;

  /// pending | applied | conflict | rejected | invalid | needs_attention | dismissed
  final String status;
  final DateTime createdAt;
  final String? circleId;
  final String? workDate;
  final int attempts;
  final DateTime? nextAttemptAt;
  final String? lastError;
  final Map<String, dynamic>? result;

  /// وقت الخادم عند التطبيق: تبقى العملية مطبقة في العرض حتى تصل لقطة أحدث منه.
  final DateTime? appliedAt;

  static const teacherAttendance = 'teacher_attendance.record';
  static const studentAttendance = 'student_attendance.record';
  static const workCreate = 'work.create';
  static const workVoid = 'work.void';
  /// تعديل عمل مرصود (update_work): المقدار والموضع والملاحظة
  static const workUpdate = 'work.update';
  static const examScores = 'exam_scores.submit';
  /// D243: حالة تسجيل الطالب (مسجّل، متوقف، منقطع) يغيّرها المعلم لحلقته
  static const enrollmentState = 'enrollment_state.set';
  /// spec/101 (D245): حضور الأسبوع (عدد أيام الحضور والغياب) في الحلقة الأسبوعية
  static const weeklyAttendance = 'weekly_attendance.record';
  /// D296 (spec/130): أسبوع الدورة كاملاً: الدروس والسورة وعدد اللقاءات وحضور الطلاب معاً
  static const courseWeek = 'course_week.record';
  /// D246: نشاط للحلقة: المختارون حاضرون بنشاط، والباقون غائبون
  static const circleActivity = 'circle_activity.record';
  /// مسح حضور طلاب في يوم (ضغطة ثانية على الحالة الحالية، طلب المالك 2026-12-08)
  static const studentAttendanceClear = 'student_attendance.clear';

  /// ما زال ينتظر الإرسال (يظهر في العرض بعلامة «بانتظار الإرسال»).
  bool get isQueued => status == 'pending' || status == 'needs_attention';

  /// يظهر أثره في العرض: المعلّق، والمطبَّق الذي لم تصل لقطته بعد.
  bool get affectsView => isQueued || status == 'applied';

  /// يحتاج قرار المعلم: تعارض، أو رفض، أو حمولة غير صالحة، أو محاولات كثيرة.
  bool get needsReview => status == 'conflict' || status == 'rejected' || status == 'invalid' || status == 'needs_attention';

  Map<String, dynamic>? get error => (result?['error'] as Map?)?.cast<String, dynamic>();

  /// نسخة بحمولة أخرى (إلغاء عمل حُلّ معرّفه قبل الإرسال).
  OutboxOp withPayload(Map<String, dynamic> p) => OutboxOp(
        seq: seq,
        opId: opId,
        opType: opType,
        payload: p,
        status: status,
        createdAt: createdAt,
        circleId: circleId,
        workDate: workDate,
        attempts: attempts,
        nextAttemptAt: nextAttemptAt,
        lastError: lastError,
        result: result,
        appliedAt: appliedAt,
      );

  factory OutboxOp.fromRow(Map<String, Object?> r) => OutboxOp(
        seq: r['seq'] as int,
        opId: r['op_id'] as String,
        opType: r['op_type'] as String,
        payload: (jsonDecode(r['payload'] as String) as Map).cast<String, dynamic>(),
        status: r['status'] as String,
        createdAt: DateTime.parse(r['created_at'] as String),
        circleId: r['circle_id'] as String?,
        workDate: r['work_date'] as String?,
        attempts: (r['attempts'] as int?) ?? 0,
        nextAttemptAt: r['next_attempt_at'] == null ? null : DateTime.parse(r['next_attempt_at'] as String),
        lastError: r['last_error'] as String?,
        result: r['result'] == null ? null : (jsonDecode(r['result'] as String) as Map).cast<String, dynamic>(),
        appliedAt: r['applied_at'] == null ? null : DateTime.parse(r['applied_at'] as String),
      );
}

/// تاريخ اليوم بصيغة الخادم YYYY-MM-DD.
String ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime dateOnly(String s) {
  final d = DateTime.parse(s);
  return DateTime(d.year, d.month, d.day);
}

/// مهلة إعادة المحاولة (07 §2): 2^n ثانية بحد 10 دقائق، مع ±20% عشوائية.
Duration backoff(int attempts, {double jitter = 0}) {
  final base = attempts >= 10 ? 600 : (1 << attempts).clamp(1, 600);
  return Duration(milliseconds: (base * 1000 * (1 + jitter)).round());
}

/// بعد هذا العدد تصبح العملية «تحتاج انتباهاً» ولا تُحذف (07 §2).
const maxAttempts = 20;
