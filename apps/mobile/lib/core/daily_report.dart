// صورة «تقرير الحلقة اليومي» (D180، spec/74): من بيانات «الحلقة اليوم» إلى صفوف الجدول.
// مثيل apps/web/lib/daily-report.ts بالحالات نفسها (test/daily_report_test.dart ↔ daily-report.test.ts).
// في السطر العربي: النطاق «من … إلى …» لا بشرطة (الشرطة تنقلب)، والتاريخ بشُرَط مائلة.
import 'quran.dart';
import 'texts.dart';

class ReportRow {
  const ReportRow({
    required this.name,
    required this.memorized,
    required this.review,
    required this.assignment,
    required this.notes,
    required this.missing,
    required this.attendance,
    this.missedNew = false,
    this.missedReview = false,
  });
  final String name;

  /// «لم يحفظ» / «لم يراجع» (D185): الخلية بالأحمر في الصورة
  final bool missedNew;
  final bool missedReview;

  /// الحفظ المنجز (أو «غائب» و«معذور» و«لم يُسجَّل»)
  final String memorized;
  final String review;
  final String assignment;
  final String notes;

  /// لم يُسجَّل له شيء بعد: يُعرض باهتاً
  final bool missing;

  /// في الدورة: الحضور بدل أعمدة الحفظ
  final String attendance;
}

const _attendance = {'present': 'حاضر', 'late': 'متأخر', 'absent': 'غائب', 'excused': 'معذور'};

/// «لم يحفظ» و«لم يراجع» لطالب حاضر (D185)
const missedLabels = {'new_memorization': 'لم يحفظ', 'review': 'لم يراجع'};
const _prefix = {'new_memorization': '', 'tathbeet': 'تثبيت: ', 'reading': 'قراءة: '};
const _memorizedOrder = ['new_memorization', 'tathbeet', 'reading'];

int? _int(Object? v) => (v as num?)?.toInt();

/// «الكهف من 1 إلى 15» أو «من الفاتحة 7 إلى البقرة 5» أو «الكهف 10»
String? ayahRange(Quran q, int? start, int? end) {
  if (start == null || end == null) return null;
  final a = q.positionOf(start);
  final b = q.positionOf(end);
  if (a == null || b == null) return null;
  if (a.surah.number == b.surah.number) {
    return a.ayah == b.ayah ? '${a.surah.name} ${a.ayah}' : '${a.surah.name} من ${a.ayah} إلى ${b.ayah}';
  }
  return 'من ${a.surah.name} ${a.ayah} إلى ${b.surah.name} ${b.ayah}';
}

/// خلية عمل واحد: النطاق إن سُجّل، وإلا المقدار
String workText(Quran q, Map w, String? measure) {
  final s = _int(w['start_idx']);
  final e = _int(w['end_idx']);
  if (w['kind'] == 'reading' && measure != null && measure != 'quran' && s != null && e != null) {
    return s == e ? 'صفحة $s' : 'من صفحة $s إلى $e';
  }
  return ayahRange(q, s, e) ?? formatQuarters((w['quarters'] as num?) ?? 0);
}

String _join(Iterable<String> xs) => xs.where((x) => x.isNotEmpty).join('، ');

/// رمز حالة التسجيل (D243)، وفارغ للمسجّل
String stateMark(Map s) => switch (s['attendance_state']) {
      'lapsed' => '○',
      'paused' => s['pause_reason'] == 'temporary' ? '◔' : '◑',
      _ => '',
    };

ReportRow reportRow(Quran q, Map s) {
  final att = s['attendance'] as Map?;
  final status = att?['status'] as String?;
  final attendance = status == null ? '' : _attendance[status] ?? '';
  final work = ((s['work'] as List?) ?? const []).cast<Map>();
  final measure = (s['program_info'] as Map?)?['measure'] as String?;
  final notes = <String>[];
  for (final n in [...work.map((w) => w['note']), att?['note']]) {
    final t = (n as String?)?.trim() ?? '';
    if (t.isNotEmpty && !notes.contains(t)) notes.add(t);
  }
  if (status == 'late') notes.insert(0, 'متأخر');
  // D243: رمز حالة التسجيل بعد الاسم كتقرير الشهر في الموقع (◔ إجازة، ◑ متقطّع، ○ منقطع)
  final mark = stateMark(s);
  final name = '${s['name'] as String? ?? ''}${mark.isEmpty ? '' : ' $mark'}';
  final shownAttendance = attendance.isEmpty ? 'لم يُسجَّل' : attendance;
  if (status == 'absent' || status == 'excused') {
    return ReportRow(name: name, memorized: attendance, review: '', assignment: '', notes: _join(notes), missing: false, attendance: shownAttendance);
  }
  // D246: يوم نشاط: حاضر، والنشاط بدل الحفظ والمراجعة (كالموقع)
  final activity = (att?['activity'] as String?)?.trim() ?? '';
  if (activity.isNotEmpty) {
    return ReportRow(name: name, memorized: 'نشاط: $activity', review: '', assignment: '', notes: _join(notes), missing: false, attendance: 'حاضر (نشاط)');
  }
  String of(List<String> kinds) {
    final xs = work.where((w) => kinds.contains(w['kind'])).toList()
      ..sort((a, b) => kinds.indexOf(a['kind'] as String).compareTo(kinds.indexOf(b['kind'] as String)));
    return _join(xs.map((w) => (_prefix[w['kind']] ?? '') + workText(q, w, measure)));
  }

  final done = of(_memorizedOrder);
  final rev = of(['review']);
  final assignment = of(['new_assignment']);
  // D185: «لم يحفظ» و«لم يراجع» حين لا عمل من نوعه
  final missed = ((att?['missed'] as List?) ?? const []).cast<Object?>();
  final missedNew = done.isEmpty && missed.contains('new_memorization');
  final missedReview = rev.isEmpty && missed.contains('review');
  final memorized = missedNew ? missedLabels['new_memorization']! : done;
  final review = missedReview ? missedLabels['review']! : rev;
  final missing = status == null || (memorized.isEmpty && review.isEmpty && assignment.isEmpty && notes.isEmpty);
  return ReportRow(
    name: name,
    memorized: missing && memorized.isEmpty ? 'لم يُسجَّل' : memorized,
    review: review,
    assignment: assignment,
    notes: _join(notes),
    missing: missing,
    attendance: shownAttendance,
    missedNew: missedNew,
    missedReview: missedReview,
  );
}

/// الصفوف بترتيب بيانات اليوم (مرتبة بالاسم في الخادم واللقطة)، كالويب
List<ReportRow> reportRows(Quran q, List<Map> students) => [for (final s in students) reportRow(q, s)];

/// اليوم والتاريخ الميلادي: «الخميس» و«26/11/2026»
({String weekday, String date}) reportDate(String iso) {
  final p = iso.substring(0, 10).split('-');
  return (weekday: weekdayName(iso), date: '${p[2]}/${p[1]}/${p[0]}');
}

/// نص الرسالة المرافقة للصورة عند المشاركة
String reportCaption(String circle, String iso) {
  final d = reportDate(iso);
  return 'تقرير الحلقة اليومي: $circle، يوم ${d.weekday} ${d.date}';
}
