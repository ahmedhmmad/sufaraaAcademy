import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/daily_report.dart' show missedLabels;
import '../../widgets/enrollment_state.dart' show isAttendanceBlocked, isIntermittent, confirmReturnToRegular, BlockedHint;
import '../../core/errors.dart';
import '../../core/mobile_health.dart';
import '../../core/next_start.dart';
import '../../core/offline_actions.dart';
import '../../core/providers.dart';
import '../../core/quran.dart';
import '../../core/sync.dart';
import '../../core/recording_day.dart';
import '../../core/save_receipt.dart';
import '../../core/program_filter.dart';
import '../../core/work_overlap.dart';
import '../../core/work_void.dart' show WorkEdit;
import '../../data/api.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../home/home_screen.dart' show StudentAvatar;
import 'circle_screen.dart';

/// «تسجيل الحفظ» بتصميم Figma الثاني (D158، spec/65 ت-8). القواعد كلها في الخادم (D53، D54، D55، D104، D128)؛ الشاشة تعرض وترسل.
/// - حضور اليوم بزرين (حاضر، غائب: D185)، ثم «الحفظ الجديد» و«المراجعة» يُحفظان معاً بضغطة واحدة.
/// - الواجب قسم مطوي؛ وبرنامج الكتاب قراءة من صفحة إلى صفحة، وبرنامج الصفحات تثبيت.
/// - «السجل السابق» من الخادم (يحتاج اتصالاً)، ومنه «آخر ما سُجّل» و«الحفظ التالي يبدأ من».
class WorkScreen extends ConsumerStatefulWidget {
  const WorkScreen({super.key, required this.circleId, required this.studentId,this.correction});
  final Map<String,dynamic>? correction;
  final String circleId;
  final String studentId;

  @override
  ConsumerState<WorkScreen> createState() => _WorkScreenState();
}

/// قسم رصد: الموضع (اختياري) والمقدار
class _Section {
  _Section(this.kind, this.onChange) {
    from.addListener(onChange);
    to.addListener(onChange);
    pages.addListener(onChange);
  }
  final String kind;
  final VoidCallback onChange;
  int? surah;
  int? endSurah;
  bool extend = false;
  final from = TextEditingController();
  final to = TextEditingController();
  final pages = TextEditingController();

  double? get amount => double.tryParse(pages.text.trim().replaceAll('٫', '.').replaceAll(',', '.'));
  /// بداية مقترحة ملأها التطبيق (D161 ب-2): لا تُعدّ إدخالاً حتى تُكتب آية النهاية أو الصفحات (كالويب)
  bool prefilled = false;
  /// آخر عدد صفحات ملأه التطبيق من الآيات (D185): يُحدَّث مع النطاق ما لم يكتب المعلم غيره
  String? auto;
  bool get touched => to.text.isNotEmpty || pages.text.trim().isNotEmpty || (!prefilled && (surah != null || from.text.isNotEmpty));

  ({int start, int end})? range(Quran q) {
    final s = surah;
    if (s == null) return null;
    final a = q.index(s, int.tryParse(from.text) ?? 0);
    final b = q.index(extend ? (endSurah ?? s) : s, int.tryParse(to.text) ?? 0);
    // داخل السورة بترتيبها، والعبور إلى سورة قبلها «تصاعدي» (D161)
    if (a == null || b == null || (b < a && (!extend || endSurah == null || endSurah == s))) return null;
    return (start: a, end: b);
  }

  /// سبب رفض الموضع بعبارة يفهمها المعلم (مثلاً: سورة المائدة آياتها 120، فلا توجد الآية 121)؛ null إن كان سليماً
  String? rangeIssue(Quran q) {
    final s = surah;
    if (s == null) return 'اختر السورة';
    final start = q.surahs[s - 1];
    final a = int.tryParse(from.text);
    if (a == null) return 'اكتب آية البداية';
    if (a < 1) return 'آية البداية تبدأ من 1';
    if (a > start.count) return 'سورة ${start.name} آياتها ${start.count}، فلا توجد الآية $a (آية البداية)';
    if (extend && endSurah == null) return 'اختر السورة التي يمتد إليها';
    final end = q.surahs[(extend ? endSurah! : s) - 1];
    final b = int.tryParse(to.text);
    if (b == null) return 'اكتب آية النهاية';
    if (b < 1) return 'آية النهاية تبدأ من 1';
    if (b > end.count) return 'سورة ${end.name} آياتها ${end.count}، فلا توجد الآية $b (آية النهاية)';
    if (range(q) == null) return 'آية النهاية ($b) قبل آية البداية ($a)، والنهاية لا تسبق البداية';
    return null;
  }

  void clear() {
    prefilled = false;
    auto = null;
    surah = null;
    endSurah = null;
    extend = false;
    from.clear();
    to.clear();
    pages.clear();
  }

  void dispose() {
    from.dispose();
    to.dispose();
    pages.dispose();
  }
}

// One single-use prefetch, isolated by API instance and session.
final _nextHistory = Provider((ref) {
  ref.watch(currentUidProvider);
  return _NextHistory(ref.watch(apiProvider));
});

class _NextHistory {
  _NextHistory(this.api);
  final TeacherApi api;
  String? id, program;
  DateTime? started;
  Future<Map<String,dynamic>?>? request;
  void warm(String student, String course) {
    id = student;
    program = course;
    started = DateTime.now();
    request = _read(student,course);
  }
  Future<Map<String,dynamic>?> _read(String student,String course) async {
    try {return await api.studentWork(student,limit:30,program:course);} catch (_) {return null;}
  }
  Future<Map<String,dynamic>> take(String student,String course) async {
    final hit = request;
    request = null;
    if (hit != null && student == id && program == course &&
        DateTime.now().difference(started!) < const Duration(seconds:4)) {
      final page = await hit;
      if (page != null) return page;
    }
    return api.studentWork(student,limit:30,program:course);
  }
}

class _WorkScreenState extends ConsumerState<WorkScreen> {
  late final _new = _Section('new_memorization', _changed);
  late final _review = _Section('review', _changed);
  late final _assignment = _Section('new_assignment', _changed);
  late final _single = _Section('reading', _changed); // الكتاب (من صفحة إلى صفحة)
  late final _tath = _Section('tathbeet', _changed); // التثبيت (D230): من سورة/آية إلى سورة/آية كالحفظ (لازم)، فرع مستقل لا يُحسب حفظاً ولا مراجعة
  final _note = TextEditingController();
  String? _att; // الحضور المختار في هذه الشاشة (null = كما هو مسجّل)؛ و'activity' = حاضر بنشاط (D246)
  final _activity = TextEditingController();
  bool _activityLoaded = false;
  /// spec/101: الحلقة أسبوعية — الحضور بعدد الأيام في شاشة الحلقة، وهنا الإنجاز فقط
  bool _weekly = false;
  /// «لم يحفظ / لم يراجع» المختار هنا (D185؛ null = كما هو مسجّل)
  List<String>? _missed;
  /// إرسال الإنجاز اليومي لولي الأمر (D185): مفعّل عند فتح كل طالب
  bool _sendGuardian = true;
  /// حالة ملخص ولي الأمر للحلقة من الخادم (null = لم تصل، كأن لا اتصال)
  Map<String, dynamic>? _gw;
  bool _fulfill = true;
  bool _busy = false;
  bool _history = false;
  String? _error;
  /// العمل القائم الذي رُفض التسجيل فوقه: يظهر مع الرسالة زر تعديله
  Map<String, dynamic>? _duplicate;
  late final DaySession _session;
  Future<List<Map<String, dynamic>>>? _past;

  List<_Section> get _sections => [_new, _review, _assignment, _single, _tath];

  /// ما كُتب هنا ولم يُحفظ يخص اليوم المعروض، فلا ينتقل إلى يوم جديد (4:00 فجراً)
  bool _unsaved() =>
      _busy || widget.correction != null || _att != null || _missed != null || _note.text.trim().isNotEmpty || _sections.any((s) => s.touched);

  void _changed() => setState(() {});

  @override
  void initState() {
    super.initState();
    _session = ref.read(daySessionProvider)..guards.add(_unsaved);
    final payload=widget.correction;
    if(payload!=null){
      final section=[_new,_review,_assignment,_single,_tath].where((s)=>s.kind==payload['p_kind']).firstOrNull;
      final start=payload['p_start_idx'] as int?;
      final end=payload['p_end_idx'] as int?;
      if(section!=null){
        if(start!=null && end!=null){
          if(section==_single){
            section.from.text=start.toString();
            section.to.text=end.toString();
          }else{
            final a=_q.positionOf(start), b=_q.positionOf(end);
            if(a!=null && b!=null){
              section.surah=a.surah.number;
              section.endSurah=b.surah.number;
              section.extend=section.surah!=section.endSurah;
              section.from.text=a.ayah.toString();
              section.to.text=b.ayah.toString();
            }
          }
        }
        if(section!=_single && payload['p_quarters'] is num){
          section.pages.text=((payload['p_quarters'] as num)/4).toString();
        }
        _note.text=payload['p_note'] as String? ?? '';
      }
    }
    _past = _loadPast();
    _loadGuardian();
  }

  Future<void> _loadGuardian() async {
    try {
      final g = await ref.read(apiProvider).guardianWaStatus(widget.circleId);
      if (mounted) setState(() => _gw = g);
    } catch (_) {} // بلا اتصال: يبقى الخيار ظاهراً ويُحاول بعد الحفظ
  }

  /// للطالب رقم واتساب لولي أمره ولم يسحب موافقته؛ null = لا نعرف (لا اتصال)
  bool? get _guardianPhone {
    final g = _gw;
    if (g == null) return null;
    final row = ((g['students'] as List?) ?? const []).cast<Map>().where((r) => r['student_id'] == widget.studentId).firstOrNull;
    return row?['has_phone'] == true;
  }

  List<String> _missedOf(Map<String, dynamic> s) =>
      _missed ?? (((s['attendance'] as Map?)?['missed'] as List?) ?? const []).map((e) => '$e').toList();

  @override
  void dispose() {
    _session.guards.remove(_unsaved);
    for (final s in _sections) {
      s.dispose();
    }
    _note.dispose();
    _activity.dispose();
    super.dispose();
  }

  Quran get _q => Quran.instance;

  /// آخر ما رُصد للطالب (لا يُرصد اليوم بلا اتصال، فيبقى فارغاً)
  /// يملأ بداية «الحفظ الجديد» بعد آخر آية مسجلة في اتجاه الطالب، أو بأول جزئه الحالي بلا سجل (D161 ب-1، ب-2)
  /// السجل السابق بعد وصوله (لحساب البداية)
  List<Map<String, dynamic>> _pastData = const [];
  /// البداية من الخادم حين يكون له أساس (آخر موضع يدوي أو رصد أو نطاق مستورد، D173)؛ لا بدايته الافتراضية (الفاتحة 1)
  int? _serverStart;
  /// البداية من نطاق آخر تقرير شهري في الملاحظات (D106)، كالويب
  ReportStart? _reportStart;
  /// «البداية مقترحة من سجله السابق (إلى النساء 176): المائدة 1» ما دامت البداية من التقرير ولم يغيّرها المعلم
  String? _startHint;
  /// موضع ذلك الاقتراح: تختفي العبارة إن غيّر المعلم السورة أو الآية
  ({int surah, String from})? _startHintPos;
  /// آخر بداية مقترحة طُبّقت: لا تُعاد فوق تعديل المعلم إلا إن تغيّر مصدرها (وصول السجل السابق)
  int? _appliedStart;
  void _prefill(Map<String, dynamic> s, List<Map<String, dynamic>> past) {
    if (_new.touched || (_new.surah != null && !_new.prefilled)) return;
    final p = s['progress'] as Map<String, dynamic>?;
    final today = _ofStudentProgram(s).where((w) => w['kind'] == 'new_memorization' && w['end_idx'] != null);
    final hist = past.where((w) => w['kind'] == 'new_memorization' && w['end_idx'] != null);
    final lastEnd = today.isNotEmpty
        ? today.map((w) => (w['end_idx'] as num).toInt()).reduce((a, b) => a > b ? a : b)
        : hist.isNotEmpty
            ? (hist.first['end_idx'] as num).toInt()
            : null;
    // ترتيب الويب (TeacherBoard.startFor): بعد آخر نطاق مسجَّل، ثم موضع الخادم إن كان له أساس، ثم نطاق آخر تقرير شهري (D106)،
    // ثم أول الجزء الحالي في اتجاه الطالب
    // نطاق التقرير الشهري (D106) للتحفيظ وحده
    final rs = samePrograms(s['program'] as String?, 'hifz') ? _reportStart : null;
    final fromReport = lastEnd == null && _serverStart == null && rs != null;
    final start = lastEnd != null
        ? _q.startAfter(lastEnd, p?['direction'] as String?, null)
        : _serverStart != null
            ? _q.positionOf(_serverStart!)
            : rs != null
                ? QuranPos(_q.surahs[rs.surah - 1], rs.ayah)
                : _q.startAfter(null, p?['direction'] as String?, ((p?['current_juz'] ?? p?['start_juz']) as num?)?.toInt());
    final key = start == null ? null : _q.index(start.surah.number, start.ayah);
    if (start == null || key == _appliedStart) return;
    if ((lastEnd != null || _serverStart != null) && _q.khatmReached(key, p)) return;
    _appliedStart = key;
    // بعد الإطار: تعديل الحقل أثناء البناء يعيد البناء
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _new.touched || (_new.surah != null && !_new.prefilled)) return;
      setState(() {
        _new.surah = start.surah.number;
        _new.from.text = '${start.ayah}';
        _new.prefilled = true;
        _startHintPos = (surah: start.surah.number, from: '${start.ayah}');
        _startHint = fromReport ? 'البداية مقترحة من سجله السابق (${rs.after}): ${start.surah.name} ${start.ayah}. غيّرها إن شئت.' : null;
      });
    });
  }

  /// آخر بداية تثبيت مقترحة طُبّقت (D230)
  int? _appliedTathStart;
  /// بداية التثبيت بعد آخر تثبيت مسجَّل للطالب (اليوم أو السابق) في اتجاهه، كالحفظ (D230)
  void _prefillTath(Map<String, dynamic> s, List<Map<String, dynamic>> past) {
    if (_tath.touched || (_tath.surah != null && !_tath.prefilled)) return;
    final today = _ofStudentProgram(s).where((w) => w['kind'] == 'tathbeet' && w['end_idx'] != null);
    final hist = past.where((w) => w['kind'] == 'tathbeet' && w['end_idx'] != null);
    final lastEnd = today.isNotEmpty
        ? today.map((w) => (w['end_idx'] as num).toInt()).reduce((a, b) => a > b ? a : b)
        : hist.isNotEmpty
            ? (hist.first['end_idx'] as num).toInt()
            : null;
    if (lastEnd == null) return;
    final start = _q.startAfter(lastEnd, (s['progress'] as Map?)?['direction'] as String?, null);
    final key = start == null ? null : _q.index(start.surah.number, start.ayah);
    if (start == null || key == _appliedTathStart) return;
    _appliedTathStart = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _tath.touched || (_tath.surah != null && !_tath.prefilled)) return;
      setState(() {
        _tath.surah = start.surah.number;
        _tath.from.text = '${start.ayah}';
        _tath.prefilled = true;
      });
    });
  }

  /// الأعمال الملغاة من هذه الشاشة (المعرّف ← آية النهاية): البداية المقترحة وآخر ما سُجّل يعودان لما قبلها فوراً
  final _voided = <String, int?>{};

  int _historyRequest = 0;
  String? _historyProgram;
  bool _historyFailed = false;

  Future<List<Map<String, dynamic>>> _loadPast({String? forProgram}) async {
    final request = ++_historyRequest;
    _historyFailed = false;
    _historyProgram = null;
    try {
      // برنامج الطالب في هذه الحلقة (spec/106): السجل والبداية من أعمال برنامجه فقط، مرشّحة في الخادم لا بعد جلب محدود
      String? program = forProgram;
      if (program == null) {
        final day = await ref.read(circleDayProvider(widget.circleId).future);
        final student = ((day['students'] as List?) ?? const []).cast<Map>()
            .where((x) => x['student_id'] == widget.studentId).first;
        program = student['program'] as String? ?? 'hifz';
      }
      if (!mounted || request != _historyRequest) return const [];
      final page = await ref.read(_nextHistory).take(widget.studentId,program);
      final items = (page['items'] as List).cast<Map<String, dynamic>>().toList();
      // ما ألغاه المعلم ولم يصل إلغاؤه للخادم بعد (بلا اتصال) لا يُحسب منه شيء
      items.removeWhere((w) => _voided.containsKey(w['id']));
      if (!mounted || request != _historyRequest) return const [];
      _historyProgram = program;
      setState(() => _pastData = items);
      unawaited(_loadSuggestions(program, request));
      return items;
    } catch (_) {
      if (request == _historyRequest) _historyFailed = true;
      return const [];
    }
  }

  Future<void> _loadSuggestions(String program, int request) async {
    int? server;
    try {
      final r = await ref.read(apiProvider).nextWorkStart(widget.studentId, program: program);
      // بلا أساس (لا موضع ولا رصد ولا نطاق مستورد) يعيد الخادم أول المصحف أو أول جزء البداية: لا يُقدَّم على نطاق التقرير
      final last = (r['last_end_idx'] as num?)?.toInt();
      if (last != null && !_voided.containsValue(last)) server = (r['start_idx'] as num?)?.toInt();
    } catch (_) {}
    ReportStart? report;
    try {
      if (program == 'hifz') report = latestReportStart(_q, await ref.read(apiProvider).reportNotes(widget.circleId, widget.studentId));
    } catch (_) {}
    if (mounted && request == _historyRequest) {
      setState(() {
        _serverStart = server;
        _reportStart = report;
      });
    }
  }

  /// أعمال اليوم من برنامج الطالب في هذه الحلقة فقط (spec/106)؛ قد يحوي رصد اليوم عملاً من حلقة ببرنامج آخر
  List<Map<String, dynamic>> _ofStudentProgram(Map s) =>
      ofProgram(((s['work'] as List?) ?? const []).cast<Map<String, dynamic>>(), s['program'] as String?);

  String _measure(Map<String, dynamic> s) => (s['program_info'] as Map?)?['measure'] as String? ?? 'quran';

  String? _status(Map<String, dynamic> s) => _weekly || _att == 'activity' ? 'present' : _att ?? (s['attendance'] as Map?)?['status'] as String?;
  String? _recActivity(Map<String, dynamic> s) => (s['attendance'] as Map?)?['activity'] as String?;
  /// D246: الطالب حاضر في نشاط (مختار هنا، أو مسجّل ولم يُغيَّر)
  bool _isAct(Map<String, dynamic> s) => !_weekly && (_att == 'activity' || (_att == null && _recActivity(s) != null));

  /// سجل واحد لكل نوع (حفظ، مراجعة، قراءة، تثبيت) للطالب في اليوم (D69): نمنعه هنا بدل أن يُرفض عند الإرسال.
  void _checkNotDuplicate(Map<String, dynamic> student, String kind) {
    if (kind == 'new_assignment') return;
    final works = (student['work'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final existing = works.where((w) => w['kind'] == kind).firstOrNull;
    if (existing != null) {
      throw _FormError('${workKinds[kind]}: ${ErrorDictionary.instance.messageFor('invalid_state', reason: 'work_already_recorded_today')}', existing);
    }
  }

  /// الأقسام المعبّأة بحسب البرنامج، مع التحقق من كل منها
  List<({String kind, double quarters, int? start, int? end, String? fulfills})> _works(Map<String, dynamic> s, bool course) {
    final out = <({String kind, double quarters, int? start, int? end, String? fulfills})>[];
    final measure = _measure(s);
    if (measure == 'book') {
      if (!_single.touched) return out;
      final max = ((s['program_info'] as Map?)?['book_pages'] as num?)?.toInt() ?? 9999;
      final a = int.tryParse(_single.from.text);
      final b = int.tryParse(_single.to.text);
      if (a == null || b == null || a < 1 || b < a || b > max) {
        throw _FormError('اكتب صفحة البداية والنهاية بين 1 و$max، والنهاية لا تسبق البداية');
      }
      _checkNotDuplicate(s, 'reading');
      out.add((kind: 'reading', quarters: (b - a + 1) * 4.0, start: a, end: b, fulfills: null));
      return out;
    }
    if (measure == 'pages') {
      if (!_tath.touched) return out;
      // النطاق لازم كالحفظ (D230)
      final r = _tath.range(_q);
      if (r == null) throw _FormError('التثبيت: ${_tath.rangeIssue(_q) ?? 'أكمل الموضع (السورة وآية البداية والنهاية)'}');
      final p = _tath.amount;
      if (p == null || p <= 0) throw _FormError('التثبيت: اختر عدد الصفحات');
      _checkNotDuplicate(s, 'tathbeet');
      out.add((kind: 'tathbeet', quarters: p * 4, start: r.start, end: r.end, fulfills: null));
      return out;
    }
    if (course) return out;
    final open = (s['open_assignments'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final missed = _missedOf(s);
    for (final sec in [_new, _review, _assignment]) {
      if (!sec.touched || missed.contains(sec.kind)) continue; // «لم يحفظ / لم يراجع»: لا موضع ولا مقدار
      final label = workKinds[sec.kind]!;
      final hasPos = sec.surah != null || sec.from.text.isNotEmpty || sec.to.text.isNotEmpty;
      final r = sec.range(_q);
      if (hasPos && r == null) throw _FormError('$label: ${sec.rangeIssue(_q)}');
      final p = sec.amount;
      if (p == null || p <= 0) throw _FormError('$label: اختر عدد الصفحات');
      _checkNotDuplicate(s, sec.kind);
      out.add((
        kind: sec.kind,
        quarters: p * 4,
        start: r?.start,
        end: r?.end,
        fulfills: sec.kind == 'new_memorization' && _fulfill && open.isNotEmpty ? open.first['id'] as String : null,
      ));
    }
    return out;
  }

  /// يُحفظ على الجهاز ويُرسل عند الاتصال (F2): الحضور أولاً ثم الأعمال، بترتيب الطابور.
  /// إتمام الجزء يحسبه الخادم: التهنئة تظهر إن أُرسل الآن.
  Future<void> _save(Map<String, dynamic> student, List<Map<String, dynamic>> all, bool course, {required bool next}) async {
    if (_busy) return;
    final actions = ref.read(offlineActionsProvider);
    final date = ref.read(selectedYmdProvider);
    setState(() {
      _error = null;
      _duplicate = null;
      _busy = true;
    });
    try {
      final recorded = (student['attendance'] as Map?)?['status'] as String?;
      final status = _status(student) ?? 'present';
      // الغائب: ما كُتب قبل اختيار «غائب» لا يُرسل (الأقسام مخفية له)
      final act = !course && _isAct(student);
      final actText = _activity.text.trim();
      if (act && actText.isEmpty) throw _FormError('اكتب النشاط');
      final recAct = _recActivity(student);
      final works = status == 'absent' || act ? const <({String kind, double quarters, int? start, int? end, String? fulfills})>[] : _works(student, course);
      // لا حد للمقدار (D161 ق-3)، لكن 20 صفحة فأكثر غير معتاد: يؤكده المعلم
      final big = works.where((w) => w.quarters >= 80).toList();
      if (big.isNotEmpty) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('مقدار كبير'),
            content: Text('المقدار ${big.map((w) => '${formatPages(w.quarters / 4)} صفحة').join(' و')} (20 صفحة فأكثر). هل هو صحيح؟'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('مراجعة')),
              TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('نعم، صحيح')),
            ],
          ),
        );
        if (ok != true) return;
      }
      // تداخل مع عمل سابق من النوع نفسه (البقرة 1–25 بعد 1–20)، ومنه ما سُجّل اليوم في حلقة أخرى: قد يكون مقصوداً، فيؤكده المعلم
      final program = student['program'] as String? ?? 'hifz';
      final ranged = works.any((w) => w.start != null && w.end != null);
      if (ranged && _historyProgram != program) {
        if (_historyFailed || _historyProgram != null) _past = _loadPast(forProgram: program);
        await _past?.timeout(const Duration(seconds: 5), onTimeout: () => const []);
        if (!mounted) return;
      }
      final verified = _historyProgram == program;
      final local = ranged
          ? ref.read(localViewsProvider).value?.workHistory(widget.circleId, widget.studentId, program, pendingOnly: verified)
          : null;
      final past = <PastRange>[
        for (final w in [..._ofStudentProgram(student), ...?local, if (verified) ..._pastData])
          if (!_voided.containsKey(w['id']))
            (kind: '${w['kind']}', start: (w['start_idx'] as num?)?.toInt(), end: (w['end_idx'] as num?)?.toInt(), date: '${w['work_date'] ?? date}'),
      ];
      var warned = false;
      for (final w in works) {
        if (w.start == null || w.end == null) continue;
        final hit = findOverlap(_q, w.kind, w.start!, w.end!, past);
        if (hit == null || !mounted) continue;
        warned = true;
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('نطاق متداخل'),
            content: Text(overlapWarning(_q, workKinds[w.kind] ?? '', w.start!, w.end!, hit)),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('مراجعة')),
              TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('نعم، احفظه')),
            ],
          ),
        );
        if (ok != true) return;
      }
      if (ranged && !verified && !warned && mounted) {
        final proceed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('تعذّر التحقق من السجل السابق'),
            content: const Text('فُحصت البيانات المتاحة على الجهاز فقط. قد يتداخل التسجيل مع عمل سابق. هل تريد المتابعة؟'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('مراجعة')),
              TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('متابعة الحفظ')),
            ],
          ),
        );
        if (proceed != true) return;
      }
      if (works.isNotEmpty && status != 'present') {
        throw _FormError(ErrorDictionary.instance.messageFor('invalid_state', reason: 'student_absent_or_excused'));
      }
      final attChanged = !_weekly && (status != recorded || (act ? actText != recAct : recAct != null && status == 'present'));
      final recordedMissed = (((student['attendance'] as Map?)?['missed'] as List?) ?? const []).map((e) => '$e').toList()..sort();
      final missed = !_weekly && status == 'present' ? (_missedOf(student).toList()..sort()) : <String>[];
      final missedChanged = !_weekly && missed.join(',') != recordedMissed.join(',');
      if (!attChanged && !missedChanged && works.isEmpty) {
        throw _FormError(_weekly ? 'أدخل إنجاز الأسبوع: من سورة/آية إلى سورة/آية أو الصفحات' : 'اختر حضور اليوم أو مقدار الحفظ أو المراجعة');
      }
      final before = (student['progress'] as Map?)?['current_juz'];
      if (!mounted) return;
      final store = await ref.read(storeProvider.future);
      if (!mounted) return;
      if (store == null) throw _FormError('تأكد من تسجيل الدخول قبل حفظ السجل.');
      final saveTime=Stopwatch()..start();
      final operationIds = <String>[];
      if (attChanged || missedChanged) {
        operationIds.add(await actions.saveAttendance(widget.circleId, date, [(studentId: widget.studentId, status: status, note: null, withNote: false)],
            missed: missedChanged && !act ? missed : null, withActivity: act || recAct != null, activity: act ? actText : null, deferSync: true));
      }
      for (final w in works) {
        operationIds.add(await actions.createWork(
          deferSync: true,
          circleId: widget.circleId,
          date: date,
          studentId: widget.studentId,
          kind: w.kind,
          quarters: w.quarters,
          startIdx: w.start,
          endIdx: w.end,
          note: _note.text,
          fulfills: w.fulfills,
        ));
      }
      if (!mounted) return;
      if (next) {
        final id = _nextStudent(all);
        if (id != null) {
          final target = all.firstWhere((s) => s['student_id'] == id);
          ref.read(_nextHistory).warm(id,target['program'] as String? ?? 'hifz');
        }
      }
      final sync = ref.read(syncProvider.notifier);
      final checkProgress = program == 'hifz' && before is int && before >= 1 && before <= 30 &&
          works.any((w) => w.end != null && (w.end! >= _q.juzEnd(before) ||
          (student['progress'] as Map?)?['direction'] == 'desc'));
      if(checkProgress)sync.requireProgress();
      final submission=sync.syncSubmission();
      final fast=next && !checkProgress && widget.correction==null;
      var waiting=false;
      await submission.timeout(fast?const Duration(milliseconds:350):const Duration(seconds:8),
          onTimeout:(){waiting=true;});
      if (!mounted || ref.read(currentUidProvider) != store.userId) return;
      final receipt = await saveReceipt(operationIds, store.op, store.wasApplied);
      if (!mounted) return;
      if (receipt.state == SaveState.review || receipt.state == SaveState.unknown) {
        final op = receipt.problem;
        final err = op?.error;
        final details = (err?['details'] as Map?)?.cast<String, dynamic>();
        final reason = err == null ? null : ApiError(err['code'] as String? ?? 'internal',
            reason: details?['reason'] as String?, details: details).message;
        final summary = switch (op?.status) {
          'conflict' => 'تعارض التسجيل مع تعديل آخر.',
          'rejected' || 'invalid' => 'رفض الخادم جزءًا من التسجيل أو كله.',
          'needs_attention' => 'توقفت محاولات الإرسال.',
          _ => 'تعذّر تأكيد نتيجة التسجيل.',
        };
        final message = [summary, ?reason, 'راجع المزامنة قبل إعادة التسجيل.'].join(' ');
        showToast(context, message, error: true);
        throw _FormError(message);
      }
      final synced = receipt.state == SaveState.confirmed;
      final notifyGuardian = _sendGuardian && _guardianPhone != false && status == 'present' &&
          (works.isNotEmpty || missed.isNotEmpty || act);
      final container = ProviderScope.containerOf(context, listen:false);
      final sid=widget.studentId, cid=widget.circleId;
      // A slow request can finish after navigation. Check the original operation IDs
      // again, and never dispatch a summary from a different account.
      Future<void> onConfirmation() async {
        try {
          if (!synced) {
            await submission;
            final finalReceipt=await saveReceipt(operationIds,store.op,store.wasApplied);
            if(finalReceipt.state!=SaveState.confirmed)return;
          }
          MobileHealth.sample('save',saveTime);
          if(notifyGuardian && container.read(currentUidProvider)==store.userId){
            await container.read(apiProvider).queueGuardianSummary(sid,cid,date);
          }
        } catch (_) { /* No automatic retry of a potentially delivered summary. */ }
      }
      if(synced || waiting)unawaited(onConfirmation());
      Object? after;
      try {
        final fresh = await ref.read(circleDayProvider(widget.circleId).future);
        after = ((fresh['students'] as List).cast<Map<String, dynamic>>().where((s) => s['student_id'] == widget.studentId).firstOrNull?['progress']
            as Map?)?['current_juz'];
      } catch (_) {}
      if (!mounted) return;
      // التهنئة لإتمام جزء فقط: الانتقال إلى الجزء التالي في اتجاه الطالب. القفزة (مثل 2 ← 22) تصحيح من الخادم
      // لنسخة قديمة على الجهاز (إعادة الحساب من الموضع، D174/D185) لا إتمام، فلا تهنئة
      final dir = (student['progress'] as Map?)?['direction'] as String?;
      if (synced && before is num && after is num && after - before == (dir == 'desc' ? -1 : 1)) await _celebrate(before.toInt(), after.toInt());
      if (!mounted) return;
      final savedFor = arabicDay(parseDate(date)!);
      showToast(context, synced ? 'تم حفظ سجل ${student['name']} ليوم $savedFor بنجاح' : 'حُفظ سجل ${student['name']} ليوم $savedFor على الجهاز، ويُرسل عند الاتصال');
      if(widget.correction!=null){Navigator.of(context).pop(synced);return;}
      if(!next)_reset();
      if (next) {
        final nextId = _nextStudent(all);
        if (nextId != null) {
          context.pushReplacement('/circle/${widget.circleId}/work/$nextId');
        } else {
          context.pop();
        }
      }
    } on _FormError catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _duplicate = e.existing;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// التالي في القائمة ممن لم يُسجَّل غائباً
  String? _nextStudent(List<Map<String, dynamic>> all) {
    final i = all.indexWhere((s) => s['student_id'] == widget.studentId);
    for (var j = i + 1; j < all.length; j++) {
      final st = (all[j]['attendance'] as Map?)?['status'];
      if (st == null || st == 'present') return all[j]['student_id'] as String;
    }
    return null;
  }

  void _reset() {
    _appliedStart = null;
    _appliedTathStart = null;
    for (final s in [_new, _review, _assignment, _single, _tath]) {
      s.clear();
    }
    _note.clear();
    _activity.clear();
    _activityLoaded = false;
    setState(() {
      _att = null;
      _missed = null;
      _sendGuardian = true;
      _past = _loadPast();
    });
  }

  Future<void> _celebrate(int from, int to) => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          icon: Container(
            width: 72,
            height: 72,
            decoration: const BoxDecoration(gradient: Brand.goldGradient, shape: BoxShape.circle),
            child: const Icon(Icons.emoji_events_outlined, color: Brand.navy, size: 38),
          ),
          title: const Text('مبارك', textAlign: TextAlign.center),
          content: Text('أتمّ الطالب الجزء $from، وانتقل إلى الجزء $to', textAlign: TextAlign.center),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('متابعة'))],
        ),
      );

  Future<void> _void(Map<String, dynamic> w) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('إلغاء العمل المرصود'),
        content: TextField(controller: reason, maxLength: 500, decoration: const InputDecoration(labelText: 'سبب الإلغاء')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('تراجع')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('إلغاء العمل')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final done = await ref.read(offlineActionsProvider).voidWork(w, reason.text.trim(), widget.circleId, ref.read(selectedYmdProvider));
      if (mounted) showToast(context, done ? 'أُلغي العمل' : 'العمل يُرسل الآن؛ ألغِه بعد لحظات', error: !done);
      if (done && mounted) _afterVoid(w);
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    }
  }

  /// بعد الإلغاء: يُستبعد العمل من السجل السابق ومن موضع الخادم المبني عليه، فتعود البداية المقترحة (الحفظ) وبطاقة
  /// «آخر ما سُجّل» (الحفظ والمراجعة والتثبيت) إلى ما قبله فوراً، ثم يُعاد التحميل من الخادم بعد وصول الإلغاء إليه
  void _afterVoid(Map<String, dynamic> w) {
    final id = w['id'] as String?;
    if (id == null) return; // لم يُرسل أصلاً: حُذف من الطابور، والسجل السابق من الخادم لا يحويه
    final end = (w['end_idx'] as num?)?.toInt();
    setState(() {
      _voided[id] = w['kind'] == 'new_memorization' ? end : null;
      _pastData = _pastData.where((x) => x['id'] != id).toList();
      if (w['kind'] == 'new_memorization' && end != null) _serverStart = null; // كان مبنياً على هذا العمل؛ يُعاد من الخادم
      _past = _past?.then((l) => l.where((x) => x['id'] != id).toList());
    });
    unawaited(ref.read(syncProvider.notifier).syncNow().then((_) {
      if (mounted) setState(() { _past = _loadPast(); });
    }));
  }

  /// تعديل عمل مرصود (كالويب TeacherBoard: الموضع والمقدار والملاحظة)، على الإنترنت ودونه
  Future<void> _edit(Map<String, dynamic> w, int? bookPages) async {
    final edit = await showDialog<WorkEdit>(context: context, builder: (_) => EditWorkDialog(w: w, bookPages: bookPages, direction: _dir));
    if (edit == null || !mounted) return;
    try {
      final done = await ref.read(offlineActionsProvider).updateWork(w, edit, widget.circleId, ref.read(selectedYmdProvider));
      if (!mounted) return;
      showToast(context, done ? 'حُفظ التعديل' : 'تعذّر التعديل: العمل لم يعد في السجل', error: !done);
      if (done) _afterEdit(w);
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    }
  }

  /// بعد التعديل (كـ _afterVoid): موضع الحفظ المقترح يُعاد من الخادم، والسجل السابق يُعاد تحميله بعد وصول التعديل
  void _afterEdit(Map<String, dynamic> w) {
    // صُحّح السجل القائم: لا تبقى رسالة الرفض ولا ما كُتب لهذا النوع (وما كُتب لنوع آخر يبقى)
    setState(() {
      _error = null;
      _duplicate = null;
      _appliedStart = null;
      _appliedTathStart = null;
      for (final s in _sections.where((s) => s.kind == w['kind'])) {
        s.clear();
      }
      if (!_sections.any((s) => s.touched)) _note.clear();
    });
    if (w['kind'] == 'new_memorization') setState(() => _serverStart = null);
    unawaited(ref.read(syncProvider.notifier).syncNow().then((_) {
      if (mounted) setState(() { _past = _loadPast(); });
    }));
  }

  Future<void> _confirmJuz() async {
    try {
      // تأكيد الختم يحتاج اتصالاً (ليس من عمليات D10)
      await ref.read(apiProvider).confirmJuzCompletion(widget.studentId);
      await ref.read(syncProvider.notifier).syncNow(force: true);
      if (mounted) showToast(context, 'أُكّد ختم القرآن');
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final day = ref.watch(circleDayProvider(widget.circleId));
    final d = day.value;
    final all = d == null ? const <Map<String, dynamic>>[] : (d['students'] as List).cast<Map<String, dynamic>>();
    final s = all.where((x) => x['student_id'] == widget.studentId).firstOrNull;
    final course = (d?['circle'] as Map?)?['type'] == 'course';
    _weekly = d?['recording_mode'] == 'weekly';
    final canRecord = s != null && !(course && _measure(s) != 'book');
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Brand.paper,
        surfaceTintColor: Brand.paper,
        automaticallyImplyLeading: false,
        titleSpacing: 8,
        title: TextButton.icon(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_forward, size: 18, color: Brand.navy),
          label: const Text('العودة للطلاب', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
        ),
      ),
      body: day.when(
        loading: () => const AsyncBody.loading(),
        error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(circleDayProvider(widget.circleId))),
        data: (_) {
          if (s == null) return const AsyncBody.empty('الطالب غير موجود في الحلقة لهذا اليوم');
          // الدورة: القراءة من كتابها المعتمد فقط (D142)، ولا حفظ ولا مراجعة
          if (!canRecord) return const AsyncBody.empty('لم يُحدَّد كتاب لهذه الدورة؛ سجّل الحضور وملاحظة المعلم من شاشة الدورة');
          return ListView(padding: const EdgeInsets.fromLTRB(17, 4, 17, 24), children: [
            _Head(student: s),
            if (!_weekly) ...[const SizedBox(height: 10), _DayLine(date: d!['date'] as String?)],
            const SizedBox(height: 14),
            _Tabs(history: _history, past: _past, onChange: (h) => setState(() => _history = h)),
            const SizedBox(height: 14),
            if (_history) _historyList() else ..._today(s, course),
          ]);
        },
      ),
      bottomNavigationBar: !canRecord || _history || (!course && isAttendanceBlocked(s))
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(children: [
                  Expanded(
                    flex: 2,
                    child: OutlineBtn(label: 'حفظ فقط', height: 56, onPressed: _busy ? null : () => _save(s, all, course, next: false)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 3,
                    child: PrimaryButton(label: widget.correction==null?'حفظ والانتقال للتالي':'حفظ التصحيح', busy: _busy, onPressed: () => _save(s, all, course, next: true)),
                  ),
                ]),
              ),
            ),
    );
  }

  /// اتجاه الطالب لاختيار سورة الامتداد تلقائياً
  String? _dir;

  List<Widget> _today(Map<String, dynamic> s, bool course) {
    _dir = (s['progress'] as Map?)?['direction'] as String?;
    if (_measure(s) == 'quran' && !course) _prefill(s, _pastData);
    if (_measure(s) == 'pages' && !course) _prefillTath(s, _pastData);
    final measure = _measure(s);
    final progress = s['progress'] as Map<String, dynamic>?;
    final works = (s['work'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final open = (s['open_assignments'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final status = _status(s);
    if (!_activityLoaded) {
      _activity.text = _recActivity(s) ?? '';
      _activityLoaded = true;
    }
    return [
      _LastRecord(past: _past, today: _ofStudentProgram(s), progress: progress),
      if (progress?['juz_completion_pending'] == true) ...[
        const SizedBox(height: 12),
        CardBox(
          color: Brand.goldSoft,
          child: Row(children: [
            const Icon(Icons.emoji_events_outlined, color: Brand.goldText),
            const SizedBox(width: 10),
            const Expanded(child: Text('بلغ نهاية آخر جزء في حفظه: راجع التسجيل ثم أكّد ختم القرآن', style: TextStyle(color: Brand.goldText))),
            TextButton(onPressed: _confirmJuz, child: const Text('تأكيد')),
          ]),
        ),
      ],
      const SizedBox(height: 16),
      if (_weekly)
        CardBox(
          color: Brand.goldSoft,
          child: const Text('رصد أسبوعي: سجّل إنجاز الأسبوع كله بالمدى، ويحسب النظام الصفحات. الحضور بعدد الأيام من شاشة الحلقة.',
              style: TextStyle(color: Brand.goldText, fontSize: 13, fontWeight: FontWeight.w700)),
        ),
      if (_weekly) const SizedBox(height: 16),
      if (!course && !_weekly) ...[
        const _Label('حضور اليوم'),
        if (isAttendanceBlocked(s))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(isIntermittent(s) ? 'اضغط «حاضر» لإعادته «مسجّلاً»' : 'غيّر الحالة إلى «مسجّل» لتسجيل حضوره', style: TextStyle(color: Brand.goldText, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        Row(children: [
          for (final k in [...attendanceLabels.keys, 'activity'])
            Expanded(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: _AttBtn(
                  status: k,
                  // D244: لا حالة تظهر مختارة للمتوقف إجازةً والمنقطع (كان «حاضر» يظهر مختاراً افتراضياً)
                  active: !isAttendanceBlocked(s) && (k == 'activity' ? _isAct(s) : !_isAct(s) && (status ?? 'present') == k),
                  onTap: !isAttendanceBlocked(s)
                      ? () => setState(() => _att = k)
                      // المتقطّع: «حاضر» يعيده «مسجّلاً» بتأكيد، ثم يُسجَّل حضوره (قرار المالك 2026-12-08)
                      : k == 'present' && isIntermittent(s)
                          ? () async {
                              if (await confirmReturnToRegular(context, ref, widget.circleId, s) && mounted) setState(() => _att = k);
                            }
                          : null,
                ),
              ),
            ),
        ]),
        if ((s['attendance'] as Map?)?['pending'] == true) const PendingTag(),
        const SizedBox(height: 16),
      ],
      // D244: المتوقف إجازةً والمنقطع: لا رصد (الرصد يشترط حضوراً، وحضورهما لا يُسجَّل)
      // (والأسبوعي كذلك، تعديل D244 مراجعة 2: لا حضور يوم فيه، فالتنبيه هنا)
      if (!course && isAttendanceBlocked(s))
        _weekly ? const BlockedHint() : const SizedBox.shrink()
      // D246: يوم نشاط: نص النشاط بدل الحفظ والمراجعة
      else if (!course && _isAct(s))
        CardBox(
          color: Brand.goldSoft,
          child: TextField(
            controller: _activity,
            maxLines: 2,
            maxLength: 500,
            decoration: const InputDecoration(labelText: 'النشاط (الطالب حاضر، ولا حفظ ولا مراجعة اليوم)', hintText: 'مثال: مسابقة القرآن في المسجد'),
          ),
        )
      // الغائب (D55، D185): لا سور ولا آيات ولا مقدار، ويكفي تسجيل غيابه (كالويب)
      else if (!course && status == 'absent')
        CardBox(
          color: StatusColors.warn.bg,
          child: Text('الطالب غائب: لا يُسجَّل له حفظ ولا مراجعة، ويكفي حفظ غيابه. لتسجيل أداء له اختر «حاضر».',
              style: TextStyle(color: StatusColors.warn.fg, fontSize: 13, fontWeight: FontWeight.w700)),
        )
      else if (measure == 'quran' && !course) ...[
        _section(_new, 'الحفظ الجديد', Icons.menu_book_outlined,
            optionalPos: false,
            startHint: !_new.touched && _new.surah == _startHintPos?.surah && _new.from.text == _startHintPos?.from ? _startHint : null,
            trailing: works.any((w) => w['kind'] == 'new_memorization') ? null : _missBtn(s, 'new_memorization'),
            missed: _missedOf(s).contains('new_memorization')),
        if (open.isNotEmpty && !_missedOf(s).contains('new_memorization'))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: CardBox(
              child: Row(children: [
                const Icon(Icons.assignment_outlined, color: Brand.goldText),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'واجب مفتوح من ${arabicDay(parseDate(open.first['work_date'])!)} (${formatPages(((open.first['quarters'] as num?) ?? 0) / 4)} صفحة): هذا الحفظ يُنجزه',
                    style: const TextStyle(color: Brand.ink, fontSize: 13),
                  ),
                ),
                Switch(value: _fulfill, activeThumbColor: Brand.gold, onChanged: (v) => setState(() => _fulfill = v)),
              ]),
            ),
          ),
        const SizedBox(height: 12),
        _section(_review, 'المراجعة', Icons.replay_outlined,
            optionalPos: true,
            trailing: works.any((w) => w['kind'] == 'review') ? null : _missBtn(s, 'review'),
            missed: _missedOf(s).contains('review')),
        const SizedBox(height: 12),
        _Collapsible(
          title: 'الواجب',
          subtitle: 'ما يحفظه الطالب للقاء القادم',
          open: _assignment.touched,
          child: _section(_assignment, null, Icons.assignment_outlined, optionalPos: true),
        ),
      ] else if (measure == 'book')
        _box(
          title: 'القراءة من كتاب «${(s['program_info'] as Map?)?['book_title'] ?? ''}»',
          icon: Icons.chrome_reader_mode_outlined,
          child: Row(children: [
            Expanded(child: _numField(_single.from, 'من صفحة')),
            const SizedBox(width: 10),
            Expanded(child: _numField(_single.to, 'إلى صفحة')),
          ]),
        )
      else if (measure == 'pages')
        _section(_tath, 'التثبيت', Icons.verified_outlined, optionalPos: false),
      const SizedBox(height: 16),
      if (!(!course && isAttendanceBlocked(s))) ...[
      const _Label('ملاحظة المعلم (اختيارية)'),
      TextField(
        controller: _note,
        maxLines: 3,
        maxLength: 500,
        decoration: const InputDecoration(hintText: 'تنبيه على التجويد أو الوقف...'),
      ),
      // إرسال الإنجاز اليومي لولي الأمر (D185): مفعّل افتراضياً، ويبقى زر الشهري في صفحة الطالب
      if (_gw == null || _gw!['enabled'] == true)
        Row(children: [
          Expanded(
            child: Text(
              _guardianPhone == false ? 'إرسال التقرير اليومي لولي الأمر (لا رقم واتساب)' : 'إرسال التقرير اليومي لولي الأمر',
              style: TextStyle(color: _guardianPhone == false ? Brand.inkMuted : Brand.navy, fontWeight: FontWeight.w700, fontSize: 14),
            ),
          ),
          Switch(
            value: _sendGuardian && _guardianPhone != false,
            activeThumbColor: Brand.gold,
            onChanged: _guardianPhone == false ? null : (v) => setState(() => _sendGuardian = v),
          ),
        ]),
      ],
      if (_error != null) ...[const SizedBox(height: 8), _ErrorBox(_error!)],
      if (_duplicate case final w?) ...[
        const SizedBox(height: 8),
        OutlineBtn(
          label: 'تعديل السجل القائم',
          icon: Icons.edit_outlined,
          height: 46,
          onPressed: () => _edit(w, ((s['program_info'] as Map?)?['book_pages'] as num?)?.toInt()),
        ),
      ],
      if (works.isNotEmpty) ...[
        const SizedBox(height: 18),
        SectionHeading(kicker: 'سجل اليوم', title: 'ما رُصد اليوم', trailing: CountBadge('${works.length}')),
        const SizedBox(height: 10),
        for (final w in works)
          _WorkRow(w: w, onVoid: () => _void(w), onEdit: () => _edit(w, ((s['program_info'] as Map?)?['book_pages'] as num?)?.toInt())),
      ],
    ];
  }

  Widget _historyList() => FutureBuilder<List<Map<String, dynamic>>>(
        future: _past,
        builder: (_, snap) {
          if (!snap.hasData) return const SizedBox(height: 160, child: AsyncBody.loading());
          final items = snap.data!;
          if (items.isEmpty) return const AsyncBody.empty('لا سجل سابق، أو لا اتصال بالإنترنت');
          return Column(children: [for (final w in items) _WorkRow(w: w, showDate: true)]);
        },
      );

  /// زر «لم يحفظ» / «لم يراجع» (D185) في رأس القسم
  Widget _missBtn(Map<String, dynamic> s, String kind) {
    if (_weekly) return const SizedBox.shrink();
    final on = _missedOf(s).contains(kind);
    return InkWell(
      onTap: () => setState(() {
        final m = _missedOf(s).toList();
        on ? m.remove(kind) : m.add(kind);
        _missed = m;
        _att ??= 'present';
      }),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: on ? StatusColors.bad.bg : Brand.white,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: on ? StatusColors.bad.bd : Brand.line, width: 1.5),
        ),
        child: Text(missedLabels[kind]!, style: TextStyle(color: on ? StatusColors.bad.fg : Brand.inkMuted, fontSize: 12, fontWeight: FontWeight.w700)),
      ),
    );
  }

  Widget _box({required String? title, required IconData icon, required Widget child, String? hint, Widget? trailing}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Brand.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: Brand.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null) ...[
            Row(children: [
              Icon(icon, size: 18, color: Brand.goldText),
              const SizedBox(width: 6),
              Text(title, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800, fontSize: 15)),
              if (hint != null) ...[
                const SizedBox(width: 6),
                Flexible(child: Text(hint, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.inkMuted, fontSize: 12))),
              ],
              if (trailing != null) ...[const Spacer(), trailing],
            ]),
            const SizedBox(height: 10),
          ],
          child,
        ]),
      );

  Widget _section(_Section sec, String? title, IconData icon, {required bool optionalPos, String? startHint, Widget? trailing, bool missed = false}) {
    if (missed) {
      // «لم يحفظ / لم يراجع» (D185): لا موضع ولا مقدار
      return _box(
        title: title,
        icon: icon,
        trailing: trailing,
        child: Text('${missedLabels[sec.kind]} اليوم. ألغِ الاختيار لتسجيل ${sec.kind == 'review' ? 'مراجعته' : 'حفظه'}.',
            style: TextStyle(color: StatusColors.bad.fg, fontSize: 13, fontWeight: FontWeight.w700)),
      );
    }
    final surahs = _q.surahs;
    final ordered = _q.surahsFor(_dir); // D296: الأقرب إلى موضع الطالب أولاً بحسب اتجاهه
    DropdownMenuItem<int> item(Surah s) => DropdownMenuItem(value: s.number, child: Text('${s.number}. ${s.name} (${s.count})'));
    final r = sec.range(_q);
    // D185: عدد الصفحات يُملأ مباشرة من صفحات الآيات في مصحف المدينة (لا «مقترح» يُضغط)، ما لم يكتب المعلم غيره
    final q = r == null ? null : _q.suggestQuarters(r.start, r.end);
    final auto = q == null || q <= 0 ? null : formatPages(q / 4);
    if (auto != null && sec.pages.text != auto && (sec.pages.text.trim().isEmpty || sec.pages.text == sec.auto)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !(sec.pages.text.trim().isEmpty || sec.pages.text == sec.auto)) return;
        sec.auto = auto;
        sec.pages.text = auto;
      });
    }
    return _box(
      title: title,
      icon: icon,
      hint: optionalPos && trailing == null ? '(السورة والآيات اختيارية)' : null,
      trailing: trailing,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (startHint != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(startHint, style: const TextStyle(color: Brand.inkMuted, fontSize: 13, height: 1.5)),
          ),
        // D161 (بطلب المالك): «السورة · من الآية · إلى الآية»؛ وحين يمتد إلى سورة أخرى تُعطَّل «إلى الآية» الأولى (حتى آخر سورتها)،
        // وتظهر سورة النهاية تلقائياً بحسب اتجاه الطالب مع آية النهاية، و«×» يلغي الامتداد ويعيد تفعيل الأولى
        DropdownButtonFormField<int>(
          key: ValueKey('${sec.kind}-${sec.surah}'),
          initialValue: sec.surah,
          isExpanded: true,
          menuMaxHeight: 420,
          decoration: const InputDecoration(labelText: 'السورة'),
          items: [for (final s in ordered) item(s)],
          onChanged: (v) => setState(() {
            sec.surah = v;
            sec.extend = false;
            sec.endSurah = null;
          }),
        ),
        const SizedBox(height: 9),
        Row(children: [
          Expanded(child: _numField(sec.from, 'من الآية')),
          const SizedBox(width: 8),
          Expanded(
            child: sec.extend && sec.surah != null
                ? TextField(
                    enabled: false,
                    controller: TextEditingController(text: '${surahs[sec.surah! - 1].count}'),
                    decoration: const InputDecoration(labelText: 'إلى الآية (آخر السورة)'),
                  )
                : _numField(sec.to, 'إلى الآية'),
          ),
        ]),
        if (sec.extend && sec.surah != null)
          Container(
            margin: const EdgeInsets.only(top: 9),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Brand.goldSoft, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.goldLight)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<int>(
                  key: ValueKey('${sec.kind}-end-${sec.endSurah}'),
                  initialValue: sec.endSurah,
                  isExpanded: true,
                  menuMaxHeight: 420,
                  decoration: const InputDecoration(labelText: 'تمتد إلى سورة'),
                  items: [for (final s in ordered.where((s) => s.number != sec.surah)) item(s)],
                  onChanged: (v) => setState(() => sec.endSurah = v),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: _numField(sec.to, 'آية النهاية')),
              IconButton(
                tooltip: 'إلغاء الامتداد',
                onPressed: () => setState(() {
                  sec.extend = false;
                  sec.endSurah = null;
                  sec.to.clear();
                }),
                icon: Icon(Icons.close, color: StatusColors.bad.fg),
              ),
            ]),
          )
        else if (sec.surah != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => setState(() {
                final n = sec.surah!;
                sec.extend = true;
                sec.endSurah = _dir == 'desc' ? (n == 1 ? 114 : n - 1) : (n == 114 ? 1 : n + 1);
                sec.to.clear();
              }),
              child: const Text('يمتد إلى سورة أخرى', style: TextStyle(color: Brand.goldText, fontSize: 13)),
            ),
          ),
        const SizedBox(height: 9),
        _amount(sec),
      ]),
    );
  }

  /// المقدار بالكتابة فقط (D185: حُذفت أزرار المقدار كلها بطلب المالك)
  Widget _amount(_Section sec) => TextField(
        controller: sec.pages,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,٫]'))],
        decoration: const InputDecoration(labelText: 'عدد الصفحات (مثل 0.5 أو 1)'),
      );

  Widget _numField(TextEditingController c, String label) => TextField(
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: label),
      );
}

class _FormError implements Exception {
  _FormError(this.message, [this.existing]);
  final String message;
  final Map<String, dynamic>? existing;
}

/// رأس الطالب: الحرف والاسم والجزء ونسبة خطته
class _Head extends StatelessWidget {
  const _Head({required this.student});
  final Map<String, dynamic> student;

  @override
  Widget build(BuildContext context) {
    final name = student['name'] as String? ?? '';
    final p = student['progress'] as Map<String, dynamic>?;
    final pp = student['program_progress'] as Map<String, dynamic>?;
    final measure = (student['program_info'] as Map?)?['measure'] as String? ?? 'quran';
    String sub = programLine(student);
    int? pct;
    if (measure == 'quran' && p?['current_juz'] != null) {
      final q = (p!['quarters_in_current_juz'] as num?) ?? 0;
      final limit = (p['juz_limit_quarters'] as num?) ?? 80;
      pct = limit == 0 ? 0 : (q / limit * 100).round();
      sub = 'الجزء ${p['current_juz']} · ${formatPages(q / 4)} من ${formatPages(limit / 4)} صفحة';
    } else if (pp?['percent'] != null) {
      pct = (pp!['percent'] as num).round();
    }
    return Row(children: [
      StudentAvatar(name),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, style: const TextStyle(color: Brand.navy, fontSize: 20, fontWeight: FontWeight.w800)),
          Text.rich(TextSpan(children: [
            TextSpan(text: sub),
            if (pct != null) ...[
              const TextSpan(text: ' · تقدم الجزء '),
              TextSpan(text: '$pct%', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w800)),
            ],
          ]), style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
        ]),
      ),
    ]);
  }
}

/// يوم الرصد الذي يُحفظ عليه ما في الشاشة
class _DayLine extends StatelessWidget {
  const _DayLine({required this.date});
  final String? date;

  @override
  Widget build(BuildContext context) {
    final d = parseDate(date);
    if (d == null) return const SizedBox.shrink();
    return Row(children: [
      const Icon(Icons.calendar_today_outlined, size: 16, color: Brand.goldText),
      const SizedBox(width: 6),
      Flexible(child: Text('يوم الرصد: ${arabicDay(d)}', style: const TextStyle(color: Brand.goldText, fontSize: 13, fontWeight: FontWeight.w700))),
    ]);
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.history, required this.past, required this.onChange});
  final bool history;
  final Future<List<Map<String, dynamic>>>? past;
  final ValueChanged<bool> onChange;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, dynamic>>>(
        future: past,
        builder: (_, snap) => Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: Brand.navyLight, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            for (final (h, label) in [(false, 'تسجيل اليوم'), (true, 'السجل السابق${snap.hasData && snap.data!.isNotEmpty ? ' (${snap.data!.length})' : ''}')])
              Expanded(
                child: InkWell(
                  onTap: () => onChange(h),
                  borderRadius: BorderRadius.circular(11),
                  child: Container(
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: history == h ? Brand.white : null, borderRadius: BorderRadius.circular(11)),
                    child: Text(label, style: TextStyle(color: history == h ? Brand.navy : Brand.inkMuted, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
          ]),
        ),
      );
}

/// «آخر ما سُجّل للطالب» و«الحفظ التالي يبدأ من»: من رصد اليوم إن وُجد، وإلا من السجل السابق
class _LastRecord extends StatelessWidget {
  const _LastRecord({required this.past, required this.today, this.progress});
  final Map<String, dynamic>? progress;
  final Future<List<Map<String, dynamic>>>? past;
  final List<Map<String, dynamic>> today;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, dynamic>>>(
        future: past,
        builder: (_, snap) {
          final all = [...today.reversed, ...?snap.data];
          if (all.isEmpty) return const SizedBox.shrink();
          final last = all.first;
          final lastNew = all.where((w) => w['kind'] == 'new_memorization' && w['end_idx'] != null).firstOrNull;
          final q = Quran.instance;
          final nextIdx = lastNew == null ? null : q.nextAyahIdx((lastNew['end_idx'] as num).toInt(), progress?['direction'] as String?);
          final khatm = q.khatmReached(nextIdx, progress);
          final next = nextIdx == null || khatm ? null : q.positionOf(nextIdx);
          final range = last['kind'] == 'reading' ? 'من صفحة ${last['start_idx']} إلى ${last['end_idx']}' : q.formatRange((last['start_idx'] as num?)?.toInt(), (last['end_idx'] as num?)?.toInt());
          return Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(color: Brand.goldSoft, borderRadius: BorderRadius.circular(14), border: Border.all(color: Brand.goldLight)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('آخر ما سُجّل للطالب', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              Text(
                [workKinds[last['kind']] ?? '', ?range, '${formatPages(((last['quarters'] as num?) ?? 0) / 4)} صفحة'].join(' · '),
                style: const TextStyle(color: Brand.ink, fontSize: 13),
              ),
              if (next != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('الحفظ التالي يبدأ من: ${next.surah.name} ${next.ayah}',
                      style: TextStyle(color: StatusColors.ok.fg, fontSize: 13, fontWeight: FontWeight.w700)),
                ),
              if (khatm)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                      progress?['juz_completion_pending'] == true
                          ? 'أتمّ الطالب حفظ القرآن الكريم كاملاً، والختم بانتظار التأكيد.'
                          : 'أتمّ الطالب حفظ القرآن الكريم كاملاً، ولا حفظ تالياً له. يمكن نقله إلى برنامج آخر كالتثبيت.',
                      style: TextStyle(color: StatusColors.ok.fg, fontSize: 13, fontWeight: FontWeight.w700)),
                ),
            ]),
          );
        },
      );
}

class _AttBtn extends StatelessWidget {
  const _AttBtn({required this.status, required this.active, required this.onTap});
  final String status;
  final bool active;
  /// null: معطَّل (D244)، فيظهر باهتاً
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = statusColor(status == 'activity' ? 'present' : status);
    return Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 42,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? c.bg : onTap == null ? Brand.paper : Brand.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? c.bd : Brand.line, width: active ? 1.5 : 1),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 7, height: 7, decoration: BoxDecoration(color: active ? c.fg : Brand.line, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(status == 'activity' ? 'نشاط' : attendanceLabels[status]!, style: TextStyle(color: active ? c.fg : Brand.inkMuted, fontWeight: active ? FontWeight.w800 : FontWeight.w500)),
        ]),
      ),
      ),
    );
  }
}

class _Collapsible extends StatefulWidget {
  const _Collapsible({required this.title, required this.subtitle, required this.open, required this.child});
  final String title;
  final String subtitle;
  final bool open;
  final Widget child;

  @override
  State<_Collapsible> createState() => _CollapsibleState();
}

class _CollapsibleState extends State<_Collapsible> {
  late bool _open = widget.open;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: () => setState(() => _open = !_open),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: Brand.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: Brand.line)),
            child: Row(children: [
              const Icon(Icons.assignment_outlined, size: 18, color: Brand.goldText),
              const SizedBox(width: 6),
              Text(widget.title, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
              const SizedBox(width: 6),
              Expanded(child: Text(widget.subtitle, style: const TextStyle(color: Brand.inkMuted, fontSize: 12))),
              Icon(_open ? Icons.expand_less : Icons.expand_more, color: Brand.inkMuted),
            ]),
          ),
        ),
        if (_open) ...[const SizedBox(height: 8), widget.child],
      ]);
}

class _WorkRow extends StatelessWidget {
  const _WorkRow({required this.w, this.onVoid, this.onEdit, this.showDate = false});
  final Map<String, dynamic> w;
  final VoidCallback? onVoid;
  final VoidCallback? onEdit;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final kind = w['kind'] as String? ?? '';
    final range = kind == 'reading'
        ? 'من صفحة ${w['start_idx']} إلى ${w['end_idx']}'
        : Quran.instance.formatRange((w['start_idx'] as num?)?.toInt(), (w['end_idx'] as num?)?.toInt());
    final date = parseDate(w['work_date']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CardBox(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(color: StatusColors.ok.bg, shape: BoxShape.circle),
            child: Icon(Icons.check, size: 16, color: StatusColors.ok.fg),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${workKinds[kind] ?? kind} · ${formatPages(((w['quarters'] as num?) ?? 0) / 4)} صفحة', style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(
                [?range, if (showDate && date != null) arabicDay(date) else hhmm(w['entered_at'] as String?)].where((x) => x.isNotEmpty).join(' · '),
                style: const TextStyle(color: Brand.inkMuted, fontSize: 13),
              ),
              if (w['note'] is String && (w['note'] as String).isNotEmpty) Text('ملاحظة: ${w['note']}', style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
              if (w['pending'] == true) const PendingTag(),
            ]),
          ),
          if (onEdit != null)
            IconButton(tooltip: 'تعديل العمل', onPressed: onEdit, icon: const Icon(Icons.edit_outlined, color: Brand.navy)),
          if (onVoid != null)
            IconButton(tooltip: 'إلغاء العمل', onPressed: onVoid, icon: Icon(Icons.delete_outline, color: StatusColors.bad.fg)),
        ]),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
      );
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: StatusColors.bad.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: StatusColors.bad.bd)),
        child: Text(text, style: TextStyle(color: StatusColors.bad.fg)),
      );
}

/// نموذج تعديل عمل مرصود (كالويب): المصحف بالسورة والآيات (فارغة تمسح الموضع، إلا الحفظ الجديد)،
/// (كالويب)، والكتاب من صفحة إلى صفحة (المقدار منها)، ومعهما عدد الصفحات والملاحظة.
class EditWorkDialog extends StatefulWidget {
  const EditWorkDialog({super.key, required this.w, this.bookPages, this.direction});
  final Map<String, dynamic> w;
  final int? bookPages;

  /// اتجاه حفظ الطالب، لترتيب قائمة السور
  final String? direction;

  @override
  State<EditWorkDialog> createState() => EditWorkDialogState();
}

class EditWorkDialogState extends State<EditWorkDialog> {
  final _q = Quran.instance;
  late final String _kind = widget.w['kind'] as String? ?? '';
  late final bool _book = _kind == 'reading';
  late final int? _start = (widget.w['start_idx'] as num?)?.toInt();
  late final int? _end = (widget.w['end_idx'] as num?)?.toInt();
  int? _surah;
  int? _endSurah;
  late final _from = TextEditingController();
  late final _to = TextEditingController();
  late final _pages = TextEditingController(text: formatPages(((widget.w['quarters'] as num?) ?? 0) / 4));
  late final _note = TextEditingController(text: widget.w['note'] as String? ?? '');
  String? _error;

  @override
  void initState() {
    super.initState();
    if (_book) {
      _from.text = _start?.toString() ?? '';
      _to.text = _end?.toString() ?? '';
    } else {
      final a = _start == null ? null : _q.positionOf(_start);
      final b = _end == null ? null : _q.positionOf(_end);
      _surah = a?.surah.number;
      _endSurah = b?.surah.number;
      _from.text = a?.ayah.toString() ?? '';
      _to.text = b?.ayah.toString() ?? '';
    }
  }

  @override
  void dispose() {
    for (final c in [_from, _to, _pages, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final note = _note.text.trim();
    if (_book) {
      final max = widget.bookPages ?? 9999;
      final a = int.tryParse(_from.text);
      final b = int.tryParse(_to.text);
      if (a == null || b == null || a < 1 || b < a || b > max) {
        return setState(() => _error = 'اكتب صفحة البداية والنهاية بين 1 و$max، والنهاية لا تسبق البداية');
      }
      Navigator.pop(context, (quarters: (b - a + 1) * 4.0, start: a, end: b, clearPosition: false, note: note));
      return;
    }
    final p = double.tryParse(_pages.text.trim().replaceAll('٫', '.').replaceAll(',', '.'));
    if (p == null || p <= 0) return setState(() => _error = 'المقدار رقم موجب، الكسور مقبولة');
    final empty = _surah == null && _endSurah == null && _from.text.isEmpty && _to.text.isEmpty;
    if (empty) {
      if (_kind == 'new_memorization') return setState(() => _error = 'الحفظ الجديد يتطلب السورة والآيات');
      Navigator.pop(context, (quarters: p * 4, start: null, end: null, clearPosition: _start != null, note: note));
      return;
    }
    final s = _surah, e = _endSurah ?? _surah;
    final a = s == null ? null : _q.index(s, int.tryParse(_from.text) ?? 0);
    final b = e == null ? null : _q.index(e, int.tryParse(_to.text) ?? 0);
    // داخل السورة بترتيبها، والعبور إلى سورة قبلها مقبول كما في نموذج الرصد والخادم (quran_range_ok، D161)
    if (a == null || b == null || (s == e && b < a)) {
      return setState(() => _error = 'أكمل الموضع: السورة وآية البداية والنهاية، والنهاية لا تسبق البداية');
    }
    Navigator.pop(context, (quarters: p * 4, start: a, end: b, clearPosition: false, note: note));
  }

  Widget _num(TextEditingController c, String label) => TextField(
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: label),
      );

  Widget _surahField(String label, int? value, ValueChanged<int?> onChanged) => DropdownButtonFormField<int>(
        initialValue: value,
        isExpanded: true,
        menuMaxHeight: 420,
        decoration: InputDecoration(labelText: label),
        items: [for (final s in _q.surahsFor(widget.direction)) DropdownMenuItem(value: s.number, child: Text('${s.number}. ${s.name} (${s.count})'))],
        onChanged: (v) => setState(() => onChanged(v)),
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('تعديل العمل المرصود'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(workKinds[_kind] ?? _kind, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            if (_book)
              Row(children: [
                Expanded(child: _num(_from, 'من صفحة')),
                const SizedBox(width: 8),
                Expanded(child: _num(_to, 'إلى صفحة')),
              ])
            else ...[
              _surahField('السورة', _surah, (v) => _surah = v),
              const SizedBox(height: 8),
              _num(_from, 'من الآية'),
              const SizedBox(height: 8),
              _surahField('سورة النهاية', _endSurah, (v) => _endSurah = v),
              const SizedBox(height: 8),
              _num(_to, 'إلى الآية'),
              const SizedBox(height: 8),
              TextField(
                controller: _pages,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,٫]'))],
                decoration: const InputDecoration(labelText: 'عدد الصفحات'),
              ),
            ],
            const SizedBox(height: 8),
            TextField(controller: _note, maxLength: 1000, decoration: const InputDecoration(labelText: 'ملاحظة')),
            if (_error != null) ...[const SizedBox(height: 6), _ErrorBox(_error!)],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('تراجع')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Brand.gold, foregroundColor: Brand.navy),
            onPressed: _save,
            child: const Text('حفظ التعديل'),
          ),
        ],
      );
}
