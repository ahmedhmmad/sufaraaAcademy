import '../core/errors.dart';
import 'outbox_op.dart';

/// العرض على الجهاز (spec/53 §2.1): «يومي» و«الحلقة اليوم» وورقة الاختبار تُبنى من آخر لقطة (teacher_offline_snapshot)
/// مع أثر العمليات المعلّقة فوقها، بنفس شكل list_teacher_day وlist_circle_day وget_exam_scoring_sheet، فلا تتغير الشاشات.
/// القرار يبقى للخادم: ما يُعرض هنا «بانتظار الإرسال» حتى يطبّقه، وأي رفض يظهر في شاشة العمليات المعلّقة.
class LocalViews {
  LocalViews(this.snapshot, List<OutboxOp> ops) : ops = ops.where((o) => o.affectsView).toList()..sort((a, b) => a.seq.compareTo(b.seq));

  final Map<String, dynamic> snapshot;
  final List<OutboxOp> ops;

  List<Map<String, dynamic>> get _circles => ((snapshot['circles'] as List?) ?? const []).cast<Map<String, dynamic>>();

  DateTime get generatedAt => DateTime.parse(snapshot['generated_at'] as String).toLocal();

  /// أقدم يوم يُسمح بالتسجيل فيه: «المرساة − نافذة المركز» (ف-3).
  DateTime get minDate => DateTime(generatedAt.year, generatedAt.month, generatedAt.day)
      .subtract(Duration(days: (snapshot['backdate_days'] as num?)?.toInt() ?? 7));

  /// مضت مدة العمل دون اتصال (D25): الإدخال مقفل حتى الاتصال، والبيانات باقية.
  bool locked(DateTime now) => now.difference(generatedAt).inDays >= ((snapshot['offline_max_days'] as num?)?.toInt() ?? 14);

  static bool _inRange(String date, Object? from, Object? to) =>
      (from == null || (from as String).compareTo(date) <= 0) && (to == null || (to as String).compareTo(date) >= 0);

  static bool _teaches(Map<String, dynamic> c, String date) =>
      ((c['teaching'] as List?) ?? const []).cast<Map>().any((t) => _inRange(date, t['valid_from'], t['valid_to']));

  static bool _scheduled(Map<String, dynamic> c, String date) {
    final wd = dateOnly(date).weekday; // الإثنين 1 .. الأحد 7 كـ isodow
    return ((c['slots'] as List?) ?? const [])
        .cast<Map>()
        .any((s) => (s['weekday'] as num).toInt() == wd && _inRange(date, s['valid_from'], s['valid_to']));
  }

  static Map? _cancellation(Map<String, dynamic> c, String date) =>
      ((c['cancellations'] as List?) ?? const []).cast<Map>().where((x) => x['work_date'] == date).firstOrNull;

  static bool _closed(Map<String, dynamic> c, String date) => ((c['closed_days'] as List?) ?? const []).contains(date);

  /// إقرار المعلم في اليوم: من اللقطة، أو من عملية معلّقة (يُعرض «حاضر» بانتظار الإرسال).
  Map<String, dynamic>? teacherAttendance(String date) {
    final rows = ((snapshot['teacher_attendance'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final row = rows.where((r) => r['work_date'] == date).firstOrNull;
    if (row != null) return row;
    final op = ops.where((o) => o.opType == OutboxOp.teacherAttendance && o.workDate == date).firstOrNull;
    if (op == null) return null;
    return {'work_date': date, 'status': 'present', 'pending': op.isQueued, 'entered_at': op.createdAt.toIso8601String()};
  }

  bool _acknowledged(String date) => const ['present', 'excused'].contains(teacherAttendance(date)?['status']);

  /// شكل list_teacher_day.
  Map<String, dynamic> teacherDay(String date, DateTime now) {
    final att = teacherAttendance(date);
    final due = <Map<String, dynamic>>[];
    final cancelled = <Map<String, dynamic>>[];
    for (final c in _circles) {
      if (!_teaches(c, date) || !_scheduled(c, date)) continue;
      final x = _cancellation(c, date);
      if (x != null) {
        cancelled.add({'id': c['id'], 'name': c['name'], 'reason': x['reason']});
      } else {
        due.add({'id': c['id'], 'name': c['name'], 'type': c['type'], 'center_id': c['center_id'], 'closed': _closed(c, date)});
      }
    }
    final isLocked = locked(now);
    return {
      'date': date,
      'today': ymd(now),
      'min_date': ymd(minDate),
      'attendance': att,
      'work_enabled': !isLocked && att != null && const ['present', 'excused'].contains(att['status']),
      'circles': due,
      'cancelled_circles': cancelled,
      'locked': isLocked,
      'snapshot_at': snapshot['generated_at'],
    };
  }

  Map<String, dynamic>? circle(String id) => _circles.where((c) => c['id'] == id).firstOrNull;

  /// شكل list_circle_day.
  Map<String, dynamic> circleDay(String circleId, String date, DateTime now) {
    final c = circle(circleId);
    if (c == null) throw const MissingCircle();
    final canPast = snapshot['can_record_past_day'] == true;
    final blocked = locked(now) || (_teaches(c, date) && !canPast && !_acknowledged(date));

    final attendance = <String, Map<String, dynamic>>{
      for (final a in ((c['attendance'] as List?) ?? const []).cast<Map<String, dynamic>>())
        if (a['work_date'] == date) a['student_id'] as String: {'status': a['status'], 'note': a['note'], 'version': a['version'], 'missed': a['missed'] ?? const []},
    };
    final works = ((c['work'] as List?) ?? const []).cast<Map<String, dynamic>>().where((w) => w['work_date'] == date).toList();
    final voided = <String>{};
    final pendingWork = <Map<String, dynamic>>[];
    for (final o in ops) {
      if (o.circleId != circleId || o.workDate != date) continue;
      final p = o.payload;
      switch (o.opType) {
        case OutboxOp.studentAttendance:
          for (final it in ((p['p_items'] as List?) ?? const []).cast<Map>()) {
            final sid = it['student_id'] as String;
            final prev = attendance[sid];
            attendance[sid] = {
              'status': it['status'],
              'note': it.containsKey('note') ? it['note'] : prev?['note'],
              // «لم يحفظ / لم يراجع» (D185): الغائب بلا شيء، وبلا مفتاح يبقى السابق (كالخادم)
              'missed': it['status'] != 'present' ? const [] : it.containsKey('missed') ? it['missed'] : (prev?['missed'] ?? const []),
              'version': prev?['version'],
              'pending': o.isQueued,
            };
          }
        case OutboxOp.workCreate:
          pendingWork.add({
            'id': 'op:${o.opId}',
            'op_id': o.opId,
            'student_id': p['p_student'],
            'kind': p['p_kind'],
            'quarters': p['p_quarters'],
            'start_idx': p['p_start_idx'],
            'end_idx': p['p_end_idx'],
            'note': p['p_note'],
            'fulfills_id': p['p_fulfills'],
            'work_date': date,
            'entered_at': o.createdAt.toIso8601String(),
            'pending': o.isQueued,
          });
        case OutboxOp.workVoid:
          voided.add(p['p_work'] as String);
      }
    }
    final fulfilled = {for (final w in pendingWork) if (w['fulfills_id'] != null) w['fulfills_id'] as String};

    // D243: تغيير الحالة المعلّق يظهر فوراً (والأحدث يغلب)
    final stateOps = <String, OutboxOp>{
      for (final o in ops)
        if (o.opType == OutboxOp.enrollmentState && o.circleId == circleId && o.affectsView) o.payload['p_enrollment'] as String: o,
    };

    final students = <Map<String, dynamic>>[];
    for (final s in ((c['students'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
      if (!_inRange(date, s['start_date'], s['end_date'])) continue;
      final sid = s['student_id'] as String;
      students.add({
        'student_id': sid,
        'name': s['name'],
        // D243: حالة التسجيل (مسجّل، متوقف، منقطع)
        'enrollment_id': s['enrollment_id'],
        ...() {
          final o = stateOps[s['enrollment_id']];
          if (o == null) {
            return {'attendance_state': s['attendance_state'], 'pause_reason': s['pause_reason'], 'expected_return': s['expected_return']};
          }
          final p = o.payload;
          return {
            'attendance_state': p['p_state'],
            'pause_reason': p['p_state'] == 'paused' ? p['p_pause_reason'] : null,
            'expected_return': p['p_pause_reason'] == 'temporary' ? p['p_expected_return'] : null,
            'state_pending': o.isQueued,
          };
        }(),
        'program': s['program'],
        'program_info': s['program_info'],
        'program_progress': s['program_progress'],
        'progress': s['progress'],
        'attendance': attendance[sid],
        'work': [
          ...works.where((w) => w['student_id'] == sid && !voided.contains(w['id'])),
          ...pendingWork.where((w) => w['student_id'] == sid),
        ],
        'open_assignments': ((s['open_assignments'] as List?) ?? const []).where((a) => !fulfilled.contains((a as Map)['id'])).toList(),
      });
    }

    return {
      'circle': {'id': c['id'], 'name': c['name'], 'type': c['type'], 'center_id': c['center_id']},
      'date': date,
      'attendance_required': blocked,
      'locked': locked(now),
      'scheduled': _scheduled(c, date),
      'cancelled': _cancellation(c, date) != null,
      'closed': _closed(c, date),
      'students': blocked ? <Map<String, dynamic>>[] : students,
    };
  }

  List<Map<String, dynamic>> get _exams => ((snapshot['exams'] as List?) ?? const []).cast<Map<String, dynamic>>();

  /// شكل my_exams_to_score.items، و«المرصود» يشمل المعلّق.
  List<Map<String, dynamic>> examsToScore() => [
        for (final e in _exams)
          {
            ...(e['exam'] as Map).cast<String, dynamic>(),
            'scored': ((examSheet((e['exam'] as Map)['id'] as String)?['rows'] as List?) ?? const [])
                .where((r) => (r as Map)['result'] != null)
                .length,
          },
      ];

  /// شكل get_exam_scoring_sheet، والنتيجة المعلّقة فوق نتيجة اللقطة (بلا مجموع: يحسبه الخادم).
  Map<String, dynamic>? examSheet(String examId) {
    final e = _exams.where((x) => (x['exam'] as Map)['id'] == examId).firstOrNull;
    if (e == null) return null;
    final sheet = (e['sheet'] as Map).cast<String, dynamic>();
    final pending = <String, Map<String, dynamic>>{};
    for (final o in ops.where((o) => o.opType == OutboxOp.examScores && o.payload['p_exam'] == examId)) {
      for (final it in ((o.payload['p_items'] as List?) ?? const []).cast<Map>()) {
        pending[it['student_id'] as String] = {...it.cast<String, dynamic>(), 'pending': o.isQueued};
      }
    }
    return {
      'exam': sheet['exam'],
      'rows': [
        for (final r in ((sheet['rows'] as List?) ?? const []).cast<Map<String, dynamic>>())
          {
            ...r,
            if (pending[r['student_id']] != null)
              'result': {
                ...?(r['result'] as Map?)?.cast<String, dynamic>(),
                ...pending[r['student_id']]!,
                'version': (r['result'] as Map?)?['version'],
              },
          },
      ],
    };
  }

  /// الإصدار الذي قرأه الجهاز لحضور طالب (للتعارض، ف-4).
  int? attendanceVersion(String circleId, String date, String studentId) {
    final c = circle(circleId);
    final a = ((c?['attendance'] as List?) ?? const [])
        .cast<Map>()
        .where((a) => a['work_date'] == date && a['student_id'] == studentId)
        .firstOrNull;
    return (a?['version'] as num?)?.toInt();
  }

  /// إصدار عمل في اللقطة.
  int? workVersion(String workId) {
    for (final c in _circles) {
      for (final w in ((c['work'] as List?) ?? const []).cast<Map>()) {
        if (w['id'] == workId) return (w['version'] as num?)?.toInt();
      }
    }
    return null;
  }

  int? examResultVersion(String examId, String studentId) {
    final e = _exams.where((x) => (x['exam'] as Map)['id'] == examId).firstOrNull;
    final rows = (((e?['sheet'] as Map?)?['rows'] as List?) ?? const []).cast<Map>();
    final r = rows.where((r) => r['student_id'] == studentId).firstOrNull;
    return ((r?['result'] as Map?)?['version'] as num?)?.toInt();
  }

  /// اسم الحلقة للعرض في شاشة العمليات المعلّقة.
  String? circleName(String? id) => id == null ? null : circle(id)?['name'] as String?;

  String? examTitle(String id) => (_exams.where((x) => (x['exam'] as Map)['id'] == id).firstOrNull?['exam'] as Map?)?['title'] as String?;
}

class MissingCircle implements LocalMessage {
  const MissingCircle();
  @override
  String toString() => 'الحلقة لم تعد ضمن حلقاتك في آخر تحديث';
}

class NoSnapshot implements LocalMessage {
  const NoSnapshot();
  @override
  String toString() => 'اتصل بالإنترنت مرة واحدة لتنزيل بيانات حلقاتك، ثم يعمل التطبيق دون اتصال';
}
