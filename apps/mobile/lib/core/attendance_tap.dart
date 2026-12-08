// حضور الطالب في شاشة الحلقة: ضغطة على حالته الحالية مرة ثانية تلغي حضور ذلك اليوم (طلب المالك 2026-12-08).
import '../data/outbox_op.dart';

/// خطة مسح حضور [ids] في يوم دون اتصال، من عمليات الحلقة واليوم المعلّقة [ops] (بترتيبها):
/// - [rewrite]: كل حضور لم يُرسل (attempts = 0) فيه أحدهم يُحذفون منه (null = تُحذف العملية إذ فرغت)؛
/// - [toServer]: من يُصفّ لهم `student_attendance.clear`: المسجَّل في اللقطة ([recorded])، أو الباقي في عملية لا تُعدَّل
///   (حضور أُرسل أو طُبّق، أو نشاط للحلقة ولو لم يُرسل؛ والمسح بعده بالترتيب يلغي أثره).
({Map<int, Map<String, dynamic>?> rewrite, List<String> toServer}) planAttendanceClear(List<OutboxOp> ops, List<String> ids,
    {required Set<String> recorded}) {
  final set = ids.toSet();
  final rewrite = <int, Map<String, dynamic>?>{};
  final remaining = <String>{};
  for (final o in ops) {
    final p = o.payload;
    if (o.opType == OutboxOp.studentAttendance) {
      final items = ((p['p_items'] as List?) ?? const []).cast<Map>();
      if (o.status == 'pending' && o.attempts == 0) {
        if (!items.any((it) => set.contains(it['student_id']))) continue;
        final kept = items.where((it) => !set.contains(it['student_id'])).toList();
        rewrite[o.seq] = kept.isEmpty ? null : {...p, 'p_items': kept};
      } else {
        remaining.addAll(items.map((it) => '${it['student_id']}'));
      }
    } else if (o.opType == OutboxOp.circleActivity) {
      remaining.addAll([for (final s in [...(p['p_students'] as List? ?? const []), ...(p['p_absent'] as List? ?? const [])]) '$s']);
    }
  }
  return (rewrite: rewrite, toServer: [for (final s in ids) if (recorded.contains(s) || remaining.contains(s)) s]);
}

/// علامة «امسح حضور اليوم» في التعديلات غير المحفوظة.
const clearAttendance = 'clear';

/// الحالة المعروضة: المعدَّلة هنا، أو المسجَّلة؛ و«الإلغاء» لا حالة.
String? shownAttendance({String? recorded, String? pending}) => pending == clearAttendance ? null : pending ?? recorded;

/// التعديل غير المحفوظ بعد ضغطة [tapped]، وnull = لا تعديل (يبقى المسجَّل كما هو).
/// - الضغط على الحالة المعروضة نفسها: يُلغى حضور اليوم (يُمسح المسجَّل، أو يُتراجع عن اختيار لم يُحفظ).
/// - غيرها: تُختار، وإن كانت هي المسجَّلة فلا تعديل.
String? attendanceAfterTap({String? recorded, String? pending, required String tapped}) {
  if (tapped == shownAttendance(recorded: recorded, pending: pending)) {
    return recorded == null ? null : clearAttendance;
  }
  return tapped == recorded ? null : tapped;
}

/// مراجعة 3 (تعديل D244): حضور طبّقه الخادم لكنه تخطّى بعض طلابه (متوقف أو منقطع، كأن رُفضت إعادة المتقطّع «مسجّلاً» قبله).
/// يعيد خطأً تُعلَّم به العملية «مرفوضة» فتظهر للمعلم في المراجعة، وإلا null.
Map<String, dynamic>? skippedAttendanceError(String opType, Map<String, dynamic> result) {
  if (opType != OutboxOp.studentAttendance) return null;
  final skipped = ((result['row'] as Map?)?['skipped'] as List?) ?? const [];
  if (skipped.isEmpty) return null;
  return {
    'code': 'invalid_state',
    'details': {'reason': 'enrollment_not_regular', 'student_ids': skipped},
  };
}
