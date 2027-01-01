import '../core/errors.dart';
import '../core/program_filter.dart';
import '../core/recording_day.dart';
import 'outbox_op.dart';

/// العرض على الجهاز (spec/53 §2.1): «يومي» و«الحلقة اليوم» وورقة الاختبار تُبنى من آخر لقطة (teacher_offline_snapshot)
/// مع أثر العمليات المعلّقة فوقها، بنفس شكل list_teacher_day وlist_circle_day وget_exam_scoring_sheet، فلا تتغير الشاشات.
/// القرار يبقى للخادم: ما يُعرض هنا «بانتظار الإرسال» حتى يطبّقه، وأي رفض يظهر في شاشة العمليات المعلّقة.
class LocalViews {
  LocalViews(this.snapshot, List<OutboxOp> ops) : reviews = ops.where((o)=>o.needsReview).toList(), ops = ops.where((o) => o.affectsView).toList()..sort((a, b) => a.seq.compareTo(b.seq));

  final Map<String, dynamic> snapshot;
  final List<OutboxOp> ops;
  final List<OutboxOp> reviews;

  List<Map<String, dynamic>> get _circles => ((snapshot['circles'] as List?) ?? const []).cast<Map<String, dynamic>>();

  /// حلقات المعلم ودوراته في اللقطة، بنوع معيّن إن طُلب
  List<Map<String, dynamic>> circlesOf(String type) => _circles.where((c) => c['type'] == type).toList();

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

  /// من بقي رصده في حلقات اليوم اليومية: بلا حضور، أو حاضر بلا عمل ولا نشاط ولا «لم يحفظ/لم يراجع» (والدورة يكفيها الحضور).
  /// 0 إن لم يُقرّ المعلم بحضوره (لم يبدأ الرصد).
  int unfinished(String date) {
    if (!_acknowledged(date)) return 0;
    var n = 0;
    for (final c in _circles) {
      if (_weekly(c) || !_teaches(c, date) || !_scheduled(c, date) || _cancellation(c, date) != null || _closed(c, date)) continue;
      final day = circleDay(c['id'] as String, date, generatedAt);
      for (final s in (day['students'] as List).cast<Map<String, dynamic>>()) {
        if (const ['paused', 'lapsed'].contains(s['attendance_state'])) continue;
        final a = s['attendance'] as Map?;
        if (a == null) {
          n++;
        } else if (c['type'] != 'course' && a['status'] == 'present' && a['activity'] == null &&
            ((a['missed'] as List?) ?? const []).isEmpty && ((s['work'] as List?) ?? const []).isEmpty) {
          n++;
        }
      }
    }
    return n;
  }

  /// شكل list_teacher_day.
  Map<String, dynamic> teacherDay(String date, DateTime now) {
    final att = teacherAttendance(date);
    final due = <Map<String, dynamic>>[];
    final cancelled = <Map<String, dynamic>>[];
    final weekly = <Map<String, dynamic>>[];
    for (final c in _circles) {
      if (_weekly(c)) {
        if (_teaches(c, date)) weekly.add(weekStatus(c, ymd(now)));
        continue;
      }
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
      'weekly_circles': weekly,
      'locked': isLocked,
      // الجلسة عبرت منتصف الليل: ما بقي من رصد يومها (null = ليس كذلك)
      'night_remaining': date == recordingDay(now) && date != ymd(now) && _acknowledged(date) ? unfinished(date) : null,
      'snapshot_at': snapshot['generated_at'],
    };
  }

  static bool _weekly(Map<String, dynamic> c) => c['recording_mode'] == 'weekly';

  /// سجلات الأسابيع في اللقطة مع المعلّق فوقها: الطالب ← نهاية الأسبوع ← السجل
  Map<String, Map<String, Map<String, dynamic>>> _weeks(Map<String, dynamic> c) {
    final out = <String, Map<String, Map<String, dynamic>>>{};
    for (final a in ((c['weekly_attendance'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
      (out[a['student_id'] as String] ??= {})[a['week_end'] as String] = Map.of(a);
    }
    for (final o in ops.where((o) => (o.opType == OutboxOp.weeklyAttendance || o.opType == OutboxOp.courseWeek) && o.circleId == c['id'])) {
      for (final it in ((o.payload['p_items'] as List?) ?? const []).cast<Map>()) {
        final sid = it['student_id'] as String;
        final prev = out[sid]?[o.workDate];
        (out[sid] ??= {})[o.workDate!] = {
          'days_present': it['days_present'],
          'days_absent': it['days_absent'],
          'note': it.containsKey('note') ? it['note'] : prev?['note'],
          'version': prev?['version'],
          'pending': o.isQueued,
        };
      }
    }
    return out;
  }

  /// أيام انعقاد الحلقة في الأسبوع المنتهي بـ[end] (الحد الأعلى لمجموع الحضور والغياب)
  int _scheduledDays(Map<String, dynamic> c, String end) {
    final e = dateOnly(end);
    var n = 0;
    for (var i = 0; i < 7; i++) {
      final d = ymd(e.subtract(Duration(days: i)));
      if (_scheduled(c, d) && _cancellation(c, d) == null) n++;
    }
    return n;
  }

  /// موعد تسجيل الحلقة الأسبوعية (spec/101): بعد 7 أيام من آخر أسبوع، وأول أسبوع مستحق فوراً.
  Map<String, dynamic> weekStatus(Map<String, dynamic> c, String today) {
    final last = _lastWeek(_weeks(c));
    final due = _nextDue(c, last) ?? today;
    final overdue = dateOnly(today).difference(dateOnly(due)).inDays;
    return {
      'id': c['id'],
      'name': c['name'],
      'type': c['type'],
      'center_id': c['center_id'],
      'last_week_end': last,
      'next_due': due,
      'due': overdue >= 0,
      'recorded_today': last == today,
      'days_overdue': overdue > 0 ? overdue : 0,
    };
  }

  static String? _lastWeek(Map<String, Map<String, Map<String, dynamic>>> weeks) {
    String? last;
    for (final byWeek in weeks.values) {
      for (final end in byWeek.keys) {
        if (last == null || end.compareTo(last) > 0) last = end;
      }
    }
    return last;
  }

  static Map<String, dynamic>? _courseInfo(Map<String, dynamic> c) =>
      _weekly(c) && c['type'] == 'course' ? (c['course_week'] as Map?)?.cast<String, dynamic>() : null;

  /// موعد الأسبوع التالي؛ والدورة تحسب أيضاً حضورها اليومي السابق (course_week_due في الخادم). null = لم يُسجَّل شيء
  static String? _nextDue(Map<String, dynamic> c, String? last) {
    final week = last == null ? null : ymd(dateOnly(last).add(const Duration(days: 7)));
    final server = _courseInfo(c)?['next_due'] as String?;
    if (week == null || server == null) return week ?? server;
    return server.compareTo(week) > 0 ? server : week;
  }

  /// عمليات أسبوع الدورة المعلّقة أو المطبَّقة لأسبوع، بترتيبها
  List<OutboxOp> courseWeekOps(String circleId, String weekEnd) =>
      ops.where((o) => o.opType == OutboxOp.courseWeek && o.circleId == circleId && o.workDate == weekEnd).toList();

  Map<String, dynamic>? _courseRecord(Map<String, dynamic> c, String weekEnd) => ((_courseInfo(c)?['records'] as List?) ?? const [])
      .cast<Map<String, dynamic>>()
      .where((r) => r['week_end'] == weekEnd)
      .firstOrNull;

  /// إصدار سجل أسبوع الدورة في اللقطة (للتعارض)
  int? courseWeekVersion(String circleId, String weekEnd) {
    final c = circle(circleId);
    return c == null ? null : (_courseRecord(c, weekEnd)?['version'] as num?)?.toInt();
  }

  /// D296: أسبوع الدورة المعروض (كـ get_course_week): آخر أسبوع مسجَّل حتى موعد التالي فيُعدَّل، وإلا الأسبوع المنتهي اليوم.
  /// null للتحفيظ وللحلقة اليومية. [date] يوم آخر لمن له التسجيل المتأخر.
  Map<String, dynamic>? _courseWeek(Map<String, dynamic> c, Map<String, Map<String, Map<String, dynamic>>> weeks, String date, String today) {
    final info = _courseInfo(c);
    if (info == null) return null;
    final past = snapshot['can_record_past_day'] == true;
    final last = _lastWeek(weeks);
    final ends = {for (final w in weeks.values) ...w.keys};
    final due = _nextDue(c, last);
    var end = last != null && today.compareTo(ymd(dateOnly(last).add(const Duration(days: 7)))) < 0 ? last : today;
    final otherDay = past && date.compareTo(today) < 0;
    if (otherDay) {
      final to = ymd(dateOnly(date).add(const Duration(days: 6)));
      final hit = ends.where((e) => e.compareTo(date) >= 0 && e.compareTo(to) <= 0).toList()..sort();
      end = hit.firstOrNull ?? date;
    }
    final recorded = ends.contains(end);
    final op = courseWeekOps(c['id'] as String, end).lastOrNull;
    final saved = _courseRecord(c, end);
    final record = op == null
        ? saved
        : <String, dynamic>{
            'week_end': end,
            'lessons': op.payload['p_lessons'],
            'current_surah': op.payload['p_surah'],
            'sessions_count': op.payload['p_sessions'],
            'version': saved?['version'],
            'pending': op.isQueued,
          };
    // سورة آخر أسبوع قبل المعروض: من السجلات والطابور، وإلا آخر سورة في الخادم
    int? previous;
    String? previousEnd;
    void consider(Object? weekEnd, Object? surah) {
      if (weekEnd is! String || surah is! num || weekEnd.compareTo(end) >= 0) return;
      if (previousEnd != null && weekEnd.compareTo(previousEnd!) < 0) return;
      previousEnd = weekEnd;
      previous = surah.toInt();
    }

    final lastSurah = info['last_surah'] as Map?;
    consider(lastSurah?['week_end'], lastSurah?['surah']);
    for (final r in ((info['records'] as List?) ?? const []).cast<Map>()) {
      consider(r['week_end'], r['current_surah']);
    }
    for (final o in ops.where((o) => o.opType == OutboxOp.courseWeek && o.circleId == c['id'])) {
      consider(o.workDate, o.payload['p_surah']);
    }
    return {
      'end': end,
      'next_due': due,
      'recorded': recorded,
      'open': recorded || otherDay || due == null || end.compareTo(due) >= 0,
      'can_edit': past || !recorded || (end == last && today.compareTo(ymd(dateOnly(end).add(const Duration(days: 7)))) < 0),
      'has_surah': info['has_surah'] == true,
      'sessions_default': (info['sessions_default'] as num?)?.toInt() ?? 1,
      'previous_surah': previous,
      'record': record,
    };
  }

  /// كل الحلقات الأسبوعية للمعلم وموعدها (للتذكير في الرئيسية)
  List<Map<String, dynamic>> weeklyDue(DateTime now) => [
        for (final c in _circles)
          if (_weekly(c) && _teaches(c, ymd(now))) weekStatus(c, ymd(now)),
      ];

  int? weeklyVersion(String circleId, String weekEnd, String studentId) {
    final c = circle(circleId);
    final a = ((c?['weekly_attendance'] as List?) ?? const [])
        .cast<Map>()
        .where((a) => a['week_end'] == weekEnd && a['student_id'] == studentId)
        .firstOrNull;
    return (a?['version'] as num?)?.toInt();
  }

  Map<String, dynamic>? circle(String id) => _circles.where((c) => c['id'] == id).firstOrNull;

  /// Reuse the day overlay so cancelled and edited offline work matches the screen.
  List<Map<String, dynamic>> workHistory(String circleId, String studentId, String program,
      {required bool pendingOnly}) {
    final circleData = circle(circleId);
    if (circleData == null) return [];
    final days = <String>{
      if (!pendingOnly)
        for (final w in (circleData['work'] as List? ?? const []).cast<Map>())
          if (w['student_id'] == studentId && w['work_date'] is String) w['work_date'] as String,
      for (final op in ops)
        if (op.circleId == circleId && op.workDate != null &&
            (op.opType == OutboxOp.workCreate || op.opType == OutboxOp.workUpdate)) op.workDate!,
    }.toList()..sort((a, b) => b.compareTo(a));
    final rows = <Map<String, dynamic>>[];
    final now = DateTime.now();
    for (final date in days) {
      final day = circleDay(circleId, date, now, onlyStudent: studentId);
      for (final s in (day['students'] as List).cast<Map>()) {
        if (s['student_id'] != studentId) continue;
        for (final w in (s['work'] as List).cast<Map<String, dynamic>>()) {
          if (pendingOnly && w['pending'] != true && w['op_id'] == null) continue;
          if (samePrograms(w['program'] as String?, program)) rows.add(w);
        }
      }
    }
    return rows;
  }

  /// شكل list_circle_day.
  Map<String, dynamic> circleDay(String circleId, String date, DateTime now, {String? onlyStudent}) {
    final c = circle(circleId);
    if (c == null) throw const MissingCircle();
    final canPast = snapshot['can_record_past_day'] == true;
    final weeklyMode = _weekly(c);
    // الحلقة الأسبوعية لا تشترط إقرار الحضور اليومي (spec/101)
    final blocked = locked(now) || (!weeklyMode && _teaches(c, date) && !canPast && !_acknowledged(date));
    final weeks = weeklyMode ? _weeks(c) : const <String, Map<String, Map<String, dynamic>>>{};
    final course = _courseWeek(c, weeks, date, ymd(now));
    // نهاية الأسبوع المعروض: في الدورة قد يكون آخر أسبوع سُجّل (للتعديل) لا اليوم المختار
    final weekEnd = course?['end'] as String? ?? date;
    final weekStart = ymd(dateOnly(weekEnd).subtract(const Duration(days: 6)));

    final attendance = <String, Map<String, dynamic>>{
      for (final a in ((c['attendance'] as List?) ?? const []).cast<Map<String, dynamic>>())
        if (a['work_date'] == date) a['student_id'] as String: {'status': a['status'], 'note': a['note'], 'version': a['version'], 'missed': a['missed'] ?? const [], 'activity': a['activity']},
    };
    final works = ((c['work'] as List?) ?? const []).cast<Map<String, dynamic>>().where((w) => w['work_date'] == date).toList();
    final voided = <String>{};
    final pendingWork = <Map<String, dynamic>>[];
    // تعديلات معلّقة أو مطبَّقة لم تصل لقطتها: بمعرّف الخادم أو بإدخال الإنشاء على الجهاز (op:…)، تُطبَّق بترتيبها
    final edits = <String, List<OutboxOp>>{};
    for (final o in ops) {
      if (o.circleId != circleId || o.workDate != date) continue;
      final p = o.payload;
      switch (o.opType) {
        case OutboxOp.workUpdate:
          for (final k in {if (p['p_work'] is String) p['p_work'] as String, if (p['p_work_op'] is String) 'op:${p['p_work_op']}'}) {
            (edits[k] ??= []).add(o);
          }
        case OutboxOp.studentAttendance:
          for (final it in ((p['p_items'] as List?) ?? const []).cast<Map>()) {
            final sid = it['student_id'] as String;
            final prev = attendance[sid];
            attendance[sid] = {
              'status': it['status'],
              'note': it.containsKey('note') ? it['note'] : prev?['note'],
              // «لم يحفظ / لم يراجع» (D185): الغائب بلا شيء، وبلا مفتاح يبقى السابق (كالخادم)
              'missed': it['status'] != 'present' ? const [] : it.containsKey('missed') ? it['missed'] : (prev?['missed'] ?? const []),
              'activity': it['status'] != 'present' ? null : it.containsKey('activity') ? it['activity'] : prev?['activity'],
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
          if (p['p_work'] is String) voided.add(p['p_work'] as String);
          // إلغاء عمل أُنشئ على الجهاز: يخفي إدخاله المعلّق فوراً وإن لم يُعرف معرّف الخادم بعد
          if (p['p_work_op'] is String) voided.add('op:${p['p_work_op']}');
        case OutboxOp.studentAttendanceClear:
          for (final sid in ((p['p_students'] as List?) ?? const []).cast<String>()) {
            attendance.remove(sid);
          }
        case OutboxOp.circleActivity:
          for (final sid in ((p['p_students'] as List?) ?? const []).cast<String>()) {
            final prev = attendance[sid];
            attendance[sid] = {'status': 'present', 'note': prev?['note'], 'missed': const [], 'activity': p['p_text'], 'version': prev?['version'], 'pending': o.isQueued};
          }
          for (final sid in ((p['p_absent'] as List?) ?? const []).cast<String>()) {
            final prev = attendance[sid];
            attendance[sid] = {'status': 'absent', 'note': prev?['note'], 'missed': const [], 'activity': null, 'version': prev?['version'], 'pending': o.isQueued};
          }
      }
    }
    final fulfilled = {for (final w in pendingWork) if (w['fulfills_id'] != null && !voided.contains(w['id'])) w['fulfills_id'] as String};

    // D243: تغيير الحالة المعلّق يظهر فوراً (والأحدث يغلب)
    final stateOps = <String, OutboxOp>{
      for (final o in ops)
        if (o.opType == OutboxOp.enrollmentState && o.circleId == circleId && o.affectsView) o.payload['p_enrollment'] as String: o,
    };

    // Index once per day. Preserve order and the pending edits overlay.
    final byStudent = <Object?, List<Map<String,dynamic>>>{};
    for (final w in works.followedBy(pendingWork)) {
      if (onlyStudent != null && w['student_id'] != onlyStudent) continue;
      if (!voided.contains(w['id'])) (byStudent[w['student_id']] ??= []).add(w);
    }
    final rejected=<Object?>{};
    for(final op in reviews){
      if(op.circleId!=circleId || (op.workDate!=date && op.workDate!=weekEnd))continue;
      rejected.add(op.payload['p_student']);
      for(final row in op.payload['p_items'] as List? ?? const []){
        if(row is Map)rejected.add(row['student_id']);
      }
    }
    final students = <Map<String, dynamic>>[];
    for (final s in ((c['students'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
      // طلاب أسبوع الدورة: من كان مسجَّلاً في أي يوم منه (كالخادم)
      if (course != null && !_inRange(weekEnd, s['start_date'], null)) continue;
      if (course != null && !_inRange(weekStart, null, s['end_date'])) continue;
      if (course == null && !_inRange(date, s['start_date'], s['end_date'])) continue;
      final sid = s['student_id'] as String;
      if (onlyStudent != null && sid != onlyStudent) continue;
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
        if(rejected.contains(sid))'sync_review':true,
        'attendance': attendance[sid],
        if (weeklyMode) 'weekly': weeks[sid]?[weekEnd],
        'work': [
          for (final w in byStudent[sid] ?? const <Map<String,dynamic>>[]) (edits[w['id']] ?? const <OutboxOp>[]).fold(
              w['op_id'] == null ? w : {...w, 'program': s['program']}, _edited),
        ],
        'open_assignments': ((s['open_assignments'] as List?) ?? const []).where((a) => !fulfilled.contains((a as Map)['id'])).toList(),
      });
    }

    return {
      'circle': {'id': c['id'], 'name': c['name'], 'type': c['type'], 'center_id': c['center_id']},
      'date': date,
      'attendance_required': blocked,
      'locked': locked(now),
      'recording_mode': weeklyMode ? 'weekly' : 'daily',
      if (weeklyMode)
        'week': {
          'start': weekStart,
          'end': weekEnd,
          'last_week_end': () {
            String? last;
            for (final byWeek in weeks.values) {
              for (final end in byWeek.keys) {
                if (end.compareTo(weekEnd) < 0 && (last == null || end.compareTo(last) > 0)) last = end;
              }
            }
            return last;
          }(),
          'scheduled_days': _scheduledDays(c, weekEnd),
          'course': ?course,
        },
      'scheduled': weeklyMode || _scheduled(c, date),
      'cancelled': !weeklyMode && _cancellation(c, date) != null,
      'closed': _closed(c, course == null ? date : weekEnd),
      'students': blocked ? <Map<String, dynamic>>[] : students,
    };
  }

  /// العمل كما يصير بعد تعديله [o] (كـ update_work): الموضع يُمسح أو يُستبدل أو يبقى، والملاحظة الفارغة تمسحها وnull تبقيها.
  static Map<String, dynamic> _edited(Map<String, dynamic> w, OutboxOp o) {
    final p = o.payload;
    final clear = p['p_clear_position'] == true;
    final setPos = !clear && (p['p_start_idx'] != null || p['p_end_idx'] != null);
    final note = p['p_note'] as String?;
    final row = o.result?['row'];
    return {
      ...w,
      if (p['p_quarters'] != null) 'quarters': p['p_quarters'],
      if (clear || setPos) 'start_idx': setPos ? p['p_start_idx'] : null,
      if (clear || setPos) 'end_idx': setPos ? p['p_end_idx'] : null,
      if (note != null) 'note': note.trim().isEmpty ? null : note.trim(),
      if (row is Map && row['version'] != null) 'version': row['version'],
      'pending': w['pending'] == true || o.isQueued,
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
