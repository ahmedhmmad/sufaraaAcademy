import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/attendance_tap.dart';
import '../../core/errors.dart';
import '../../core/mobile_health.dart';
import '../../core/offline_actions.dart';
import '../../core/providers.dart';
import '../../core/recording_day.dart';
import '../../core/sync.dart';
import '../../data/api.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../../widgets/enrollment_state.dart';
import 'course_week_form.dart';

StatusColor statusColor(String s) => switch (s) {
      'present' => StatusColors.ok,
      'absent' => StatusColors.bad,
      _ => StatusColors.info,
    };

/// للطالب كتاب يُقرأ منه (برنامج تحفيظ بكتاب، أو كتاب الدورة المعتمد D142)
bool hasBook(Map<String, dynamic> s) => (s['program_info'] as Map?)?['measure'] == 'book';

/// سطر البرنامج تحت اسم الطالب: «تحفيظ · الجزء 27» أو «القراءة العربية · ص 14»، و«دورة» في الدورة
/// (الدورة حضور وغياب + كتابها المعتمد إن ضُبط، D142؛ ولا حفظ فيها ولا مراجعة، كما في الويب CourseAttendance).
String programLine(Map<String, dynamic> s, {String? circleType}) {
  final info = s['program_info'] as Map<String, dynamic>?;
  if (circleType == 'course') {
    if (!hasBook(s)) return 'دورة';
    final p = s['program_progress'] as Map?;
    final last = p?['last_page'];
    final pct = p?['percent'];
    return 'دورة · كتاب «${info?['book_title'] ?? ''}»${last == null ? '' : ' · ص $last'}${pct == null ? '' : ' · ${(pct as num).round()}%'}';
  }
  final measure = info?['measure'] as String? ?? 'quran';
  if (measure == 'book') {
    final last = (s['program_progress'] as Map?)?['last_page'];
    return '${info?['name'] ?? 'قراءة'}${last == null ? '' : ' · ص $last'}';
  }
  if (measure == 'pages') return info?['name'] as String? ?? 'تثبيت';
  final juz = (s['progress'] as Map?)?['current_juz'];
  return 'تحفيظ${juz == null ? '' : ' · الجزء $juz'}';
}

/// «الحلقة اليوم»: تسجيل حضور الطلاب (الجميع بضغطة) ثم الانتقال لرصد الحاضر والمتأخر فقط (D55).
class CircleScreen extends ConsumerStatefulWidget {
  const CircleScreen({super.key, required this.circleId});
  final String circleId;

  @override
  ConsumerState<CircleScreen> createState() => _CircleScreenState();
}

class _CircleScreenState extends ConsumerState<CircleScreen> {
  final _openTime=Stopwatch()..start();
  /// تعديلات لم تُحفظ بعد: معرّف الطالب ← الحالة
  final Map<String, String> _pending = {};
  /// spec/101: حضور الأسبوع غير المحفوظ (الحضور، الغياب)
  final Map<String, (int, int)> _pendingWeek = {};
  bool _saving = false;
  /// D296: في نموذج أسبوع الدورة تعديل لم يُحفظ
  bool _courseDirty = false;

  bool get _dirty => _pending.isNotEmpty || _pendingWeek.isNotEmpty || _courseDirty;

  /// ما لم يُحفظ يخص اليوم المعروض، فلا ينتقل إلى يوم جديد (4:00 فجراً)
  late final DaySession _session;
  bool _unsaved() => _dirty || _saving;

  @override
  void initState() {
    super.initState();
    _session = ref.read(daySessionProvider)..guards.add(_unsaved);
  }

  @override
  void dispose() {
    _session.guards.remove(_unsaved);
    super.dispose();
  }

  (int, int)? _weekOf(Map<String, dynamic> s) {
    final p = _pendingWeek[s['student_id']];
    if (p != null) return p;
    final w = s['weekly'] as Map?;
    if (w == null) return null;
    return ((w['days_present'] as num).toInt(), (w['days_absent'] as num).toInt());
  }

  /// حضور الأسبوع: يُحفظ على الجهاز فوراً ويُرسل عند الاتصال (spec/101)
  Future<bool> _saveWeek(String weekEnd) async {
    if (_pendingWeek.isEmpty) return true;
    setState(() => _saving = true);
    try {
      final items = [for (final e in _pendingWeek.entries) (studentId: e.key, present: e.value.$1, absent: e.value.$2)];
      await ref.read(offlineActionsProvider).saveWeeklyAttendance(widget.circleId, weekEnd, items);
      final n = items.length;
      _pendingWeek.clear();
      if (mounted) showToast(context, 'حُفظ حضور الأسبوع لـ$n ${n == 1 ? 'طالب' : 'طلاب'}');
      return true;
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editWeek(Map<String, dynamic> student, int maxDays) async {
    final cur = _weekOf(student) ?? (maxDays, 0);
    final p = TextEditingController(text: '${cur.$1}');
    final a = TextEditingController(text: '${cur.$2}');
    final res = await showDialog<(int, int)>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        final pi = int.tryParse(p.text.trim());
        final ai = int.tryParse(a.text.trim());
        final ok = pi != null && ai != null && pi >= 0 && ai >= 0 && pi + ai <= maxDays;
        return AlertDialog(
          title: Text('حضور الأسبوع · ${student['name']}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: p, keyboardType: TextInputType.number, onChanged: (_) => set(() {}), decoration: const InputDecoration(labelText: 'أيام الحضور')),
            const SizedBox(height: 8),
            TextField(controller: a, keyboardType: TextInputType.number, onChanged: (_) => set(() {}), decoration: const InputDecoration(labelText: 'أيام الغياب')),
            const SizedBox(height: 8),
            Text(ok ? 'أيام الحلقة في الأسبوع: $maxDays' : 'مجموع الحضور والغياب لا يتجاوز $maxDays أيام',
                style: TextStyle(color: ok ? Brand.inkMuted : StatusColors.bad.fg, fontSize: 13)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('تراجع')),
            TextButton(onPressed: ok ? () => Navigator.pop(c, (pi, ai)) : null, child: const Text('تم')),
          ],
        );
      }),
    );
    if (res != null && mounted) setState(() => _pendingWeek[student['student_id'] as String] = res);
  }

  String? _statusOf(Map<String, dynamic> s) =>
      shownAttendance(recorded: (s['attendance'] as Map?)?['status'] as String?, pending: _pending[s['student_id']]);

  /// ضغطة على حالة: تُختار، والضغط على الحالة الحالية مرة ثانية يلغي حضور اليوم (طلب المالك 2026-12-08).
  /// من رُصد له عمل اليوم لا يُلغى حضوره قبل إلغاء العمل (الرصد يشترط الحضور).
  Future<void> _tapStatus(Map<String, dynamic> s, String tapped) async {
    final id = s['student_id'] as String;
    if (isAttendanceBlocked(s)) {
      if (tapped != 'present' || !isIntermittent(s)) return;
      if (!await confirmReturnToRegular(context, ref, widget.circleId, s)) return;
      if (mounted) setState(() => _pending[id] = 'present');
      return;
    }
    final att = s['attendance'] as Map?;
    // D246: الحاضر بنشاط حالته «نشاط»، فالضغط على «حاضر» يختار الحضور بلا نشاط لا الإلغاء
    final recorded = att?['activity'] != null ? 'activity' : att?['status'] as String?;
    final next = attendanceAfterTap(recorded: recorded, pending: _pending[id], tapped: tapped);
    if (next == clearAttendance && ((s['work'] as List?) ?? const []).isNotEmpty) {
      showToast(context, 'رُصد لـ${s['name']} عمل اليوم: ألغِه من «رصد الأداء» قبل إلغاء حضوره', error: true);
      return;
    }
    setState(() => next == null ? _pending.remove(id) : _pending[id] = next);
  }

  /// يُحفظ على الجهاز فوراً ويُرسل عند الاتصال (F2). الإصدار المقروء يُرسل معه، فتعديل غيرك بعده يعود تعارضاً
  /// يُعرض عليك في «العمليات المعلّقة» (ف-4). والملاحظة المحفوظة تُرسل مع الحالة لأن الخادم يستبدلها معها.
  Future<bool> _save(List<Map<String, dynamic>> students) async {
    if (_pending.isEmpty) return true;
    setState(() => _saving = true);
    try {
      final notes = {
        for (final s in students) s['student_id'] as String: (s['attendance'] as Map?)?['note'] as String?,
      };
      final acts = {
        for (final s in students)
          if (((s['attendance'] as Map?)?['activity'] as String?) != null) s['student_id'] as String,
      };
      // D246: «حاضر» أو «غائب» لطالب له نشاط يزيل النشاط
      final marks = {for (final e in _pending.entries) if (e.value != clearAttendance) e.key: e.value};
      final items = [
        for (final e in marks.entries)
          if (!acts.contains(e.key)) (studentId: e.key, status: e.value, note: notes[e.key], withNote: true),
      ];
      final clear = [
        for (final e in marks.entries)
          if (acts.contains(e.key)) (studentId: e.key, status: e.value, note: notes[e.key], withNote: true),
      ];
      // الضغطة الثانية على الحالة: يُلغى حضور اليوم
      final unmark = [for (final e in _pending.entries) if (e.value == clearAttendance) e.key];
      final actions = ref.read(offlineActionsProvider);
      final date = ref.read(selectedYmdProvider);
      if (items.isNotEmpty) await actions.saveAttendance(widget.circleId, date, items);
      if (clear.isNotEmpty) await actions.saveAttendance(widget.circleId, date, clear, withActivity: true, activity: null);
      if (unmark.isNotEmpty) await actions.clearAttendance(widget.circleId, date, unmark);
      final n = items.length + clear.length;
      _pending.clear();
      if (mounted) {
        showToast(context, [
          if (n > 0) 'حُفظ حضور $n ${n == 1 ? 'طالب' : 'طلاب'}',
          if (unmark.isNotEmpty) 'أُلغي حضور ${unmark.length} ${unmark.length == 1 ? 'طالب' : 'طلاب'}',
        ].join('، '));
      }
      return true;
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// الدورة: ملاحظة المعلم فقط، تُحفظ مع حالة الحضور (لا رصد أعمال)، كما في الويب.
  Future<void> _openNote(List<Map<String, dynamic>> students, Map<String, dynamic> student) async {
    if (!await _save(students)) return;
    if (!mounted) return;
    final id = student['student_id'] as String;
    Map<String, dynamic> current = student;
    try {
      final fresh = await ref.read(circleDayProvider(widget.circleId).future);
      current = _students(fresh).firstWhere((x) => x['student_id'] == id, orElse: () => student);
    } catch (_) {}
    if (!mounted) return;
    final att = current['attendance'] as Map?;
    final status = att?['status'] as String?;
    if (status == null) return;
    final ctl = TextEditingController(text: att?['note'] as String? ?? '');
    final note = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('ملاحظة المعلم · ${student['name']}'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          maxLines: 4,
          maxLength: 500,
          decoration: const InputDecoration(hintText: 'ملاحظة قصيرة عن أداء الطالب في الدورة...'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('تراجع')),
          TextButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    if (note == null || !mounted) return;
    try {
      await ref.read(offlineActionsProvider).saveAttendance(
        widget.circleId,
        ref.read(selectedYmdProvider),
        [(studentId: id, status: status, note: note, withNote: true)],
      );
      if (mounted) showToast(context, 'حُفظت ملاحظة ${student['name']}');
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    }
  }

  /// D246: «نشاط» لطالب واحد: مربع نص فقط (لا حفظ ولا مراجعة)، والطالب حاضر
  Future<void> _studentActivity(List<Map<String, dynamic>> students, Map<String, dynamic> student) async {
    if (!await _save(students)) return;
    if (!mounted) return;
    final ctl = TextEditingController(text: (student['attendance'] as Map?)?['activity'] as String? ?? '');
    final text = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('نشاط · ${student['name']}'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          maxLines: 3,
          maxLength: 500,
          decoration: const InputDecoration(hintText: 'مثال: مسابقة القرآن في المسجد'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('تراجع')),
          TextButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    if (text == null || text.isEmpty || !mounted) return;
    try {
      await ref.read(offlineActionsProvider).saveAttendance(
        widget.circleId,
        ref.read(selectedYmdProvider),
        [(studentId: student['student_id'] as String, status: 'present', note: null, withNote: false)],
        withActivity: true,
        activity: text,
      );
      if (mounted) showToast(context, 'سُجّل نشاط ${student['name']}');
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    }
  }

  /// D246: «نشاط للحلقة»: نص واحد، واختيار من شهده (الكل افتراضياً)، ومن لم يُختر يُسجَّل غائباً (ق-3)
  Future<void> _circleActivity(List<Map<String, dynamic>> students) async {
    if (!await _save(students)) return;
    if (!mounted) return;
    final eligible = students.where((s) => !isAttendanceBlocked(s)).toList();
    final text = TextEditingController();
    final picked = {for (final s in eligible) s['student_id'] as String};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Text('نشاط للحلقة'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(shrinkWrap: true, children: [
              TextField(controller: text, maxLines: 2, maxLength: 500, decoration: const InputDecoration(labelText: 'النشاط', hintText: 'مثال: رحلة إلى معرض الكتاب')),
              const Text('من شهد النشاط؟ (من لم يُختر يُسجَّل غائباً)', style: TextStyle(color: Brand.inkMuted, fontSize: 12)),
              for (final s in eligible)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: picked.contains(s['student_id']),
                  title: Text('${s['name']}'),
                  onChanged: (v) => setD(() => v == true ? picked.add(s['student_id'] as String) : picked.remove(s['student_id'])),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('تراجع')),
            TextButton(
              onPressed: () {
                if (text.text.trim().isEmpty || picked.isEmpty) return;
                Navigator.pop(c, true);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(offlineActionsProvider).saveCircleActivity(
            widget.circleId,
            ref.read(selectedYmdProvider),
            text.text.trim(),
            picked.toList(),
            [for (final s in eligible) if (!picked.contains(s['student_id'])) s['student_id'] as String],
          );
      if (mounted) showToast(context, 'سُجّل النشاط: ${picked.length} حاضر');
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    }
  }

  Future<void> _openWork(List<Map<String, dynamic>> students, String studentId) async {
    // الرصد يشترط حضوراً محفوظاً في الخادم: نحفظ المعلّق أولاً
    if (!await _save(students)) return;
    if (mounted) await context.push('/circle/${widget.circleId}/work/$studentId');
  }

  @override
  Widget build(BuildContext context) {
    final day = ref.watch(circleDayProvider(widget.circleId));
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('حضور غير محفوظ'),
            content: const Text('لم تحفظ حضور الطلاب بعد. هل تخرج دون حفظ؟'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('البقاء')),
              TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('الخروج دون حفظ')),
            ],
          ),
        );
        if (leave == true && context.mounted) {
          _pending.clear();
          _pendingWeek.clear();
          _courseDirty = false;
          context.pop();
        }
      },
      child: Scaffold(
        body: Column(children: [
          AppHeader(title: day.value?['week'] != null ? 'رصد الأسبوع' : 'الحلقة اليوم', onBack: () => Navigator.maybePop(context)),
          if ((day.value?['circle'] as Map?)?['type'] == 'course')
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: SizedBox(
                width: double.infinity,
                child: OutlineBtn(label: 'إضافة طلاب الدورة', icon: Icons.group_add_outlined, height: 44, onPressed: () => context.push('/student/new?circle=${widget.circleId}')),
              ),
            ),
          Expanded(
            child: day.when(
              loading: () => const AsyncBody.loading(),
              error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(circleDayProvider(widget.circleId))),
              data: _body,
            ),
          ),
        ]),
        bottomNavigationBar: day.value == null || (day.value!['students'] as List).isEmpty || day.value!['closed'] == true || (day.value!['week'] as Map?)?['course'] != null
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: day.value!['week'] != null
                      ? PrimaryButton(
                          label: 'حفظ حضور الأسبوع',
                          busy: _saving,
                          onPressed: _pendingWeek.isEmpty ? null : () => _saveWeek((day.value!['week'] as Map)['end'] as String),
                        )
                      : PrimaryButton(
                          label: 'حفظ حضور الطلاب',
                          busy: _saving,
                          onPressed: _pending.isEmpty ? null : () => _save(_students(day.value!)),
                        ),
                ),
              ),
      ),
    );
  }

  // D243: المسجّلون ثم المتوقفون ثم المنقطعون
  List<Map<String, dynamic>> _students(Map<String, dynamic> d) => sortByEnrollmentState((d['students'] as List).cast<Map<String, dynamic>>());

  Widget _body(Map<String, dynamic> d) {
    if(_openTime.isRunning) WidgetsBinding.instance.addPostFrameCallback((_) { if(mounted) MobileHealth.sample('circle',_openTime); });
    final circle = d['circle'] as Map<String, dynamic>;
    final students = _students(d);
    final type = circle['type'] as String? ?? 'hifz';

    if (d['attendance_required'] == true) {
      return const AsyncBody.empty('أقرّ حضورك أولاً من الرئيسية لتظهر أسماء الطلاب');
    }
    if ((d['week'] as Map?)?['course'] != null) {
      return CourseWeekForm(
        circleId: widget.circleId,
        day: d,
        students: students,
        onDirty: (v) => setState(() => _courseDirty = v),
        onBook: (s) => context.push('/circle/${widget.circleId}/work/${s['student_id']}'),
      );
    }
    if (d['week'] != null) return _weekBody(d, (d['week'] as Map).cast<String, dynamic>());
    final counts = {for (final k in attendanceLabels.keys) k: students.where((s) => _statusOf(s) == k).length};
    final closed = d['closed'] == true;
    final blockReason = d['cancelled'] == true
        ? 'الحلقة ملغاة في هذا اليوم'
        : d['scheduled'] == false
            ? 'لا موعد للحلقة في هذا اليوم'
            : closed
                ? 'اليوم مغلق، التعديل للمشرف'
                : null;

    return RefreshIndicator(
      color: Brand.gold,
      onRefresh: () => ref.read(syncProvider.notifier).syncNow(force: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          CardBox(
            stripe: kindStripe(type),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(arabicDay(parseDate(d['date'])!),
                        style: const TextStyle(color: Brand.goldText, fontSize: 13, fontWeight: FontWeight.w500)),
                    Text(circle['name'] as String? ?? '', style: Theme.of(context).textTheme.titleLarge),
                  ]),
                ),
                KindTag(type),
              ]),
              const SizedBox(height: 12),
              Wrap(spacing: 14, runSpacing: 6, children: [
                for (final e in attendanceLabels.entries)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: statusColor(e.key).fg, shape: BoxShape.circle)),
                    const SizedBox(width: 5),
                    Text('${e.value} ', style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
                    Text('${counts[e.key]}', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
                  ]),
              ]),
            ]),
          ),
          if (students.isNotEmpty) ...[
            const SizedBox(height: 10),
            // صورة تقرير اليوم لكل الطلاب ومشاركتها بواتساب (D180)
            OutlineBtn(
              label: 'مشاركة تقرير اليوم',
              icon: Icons.ios_share,
              onPressed: () async {
                if (_pending.isNotEmpty && !await _save(students)) return;
                if (mounted) await context.push('/circle/${widget.circleId}/report');
              },
            ),
          ],
          if (blockReason != null) ...[
            const SizedBox(height: 12),
            CardBox(
              color: Brand.navyLight,
              child: Row(children: [
                Icon(closed ? Icons.lock_outline : Icons.info_outline, color: Brand.navy),
                const SizedBox(width: 10),
                Expanded(child: Text(blockReason, style: const TextStyle(color: Brand.navy))),
              ]),
            ),
          ],
          const SizedBox(height: 18),
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('حضور الطلاب', style: Theme.of(context).textTheme.titleMedium),
                Text('${students.length} ${students.length == 1 ? 'طالب' : 'طلاب'} في ${type == 'course' ? 'الدورة' : 'الحلقة'}',
                    style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
              ]),
            ),
            if (!closed && students.isNotEmpty)
              OutlineBtn(
                label: 'تسجيل حضور الجميع',
                icon: Icons.done_all,
                onPressed: () => setState(() {
                  // D243: «حضور الجميع» للمسجّلين؛ المتوقف والمنقطع يُسجَّلان فرداً (وحضورهما يعيدهما مسجّلَين)
                  for (final s in students.where(isRegularEnrollment)) {
                    _pending[s['student_id'] as String] = 'present';
                  }
                }),
              ),
          ]),
          if (!closed && students.any((s) => !isAttendanceBlocked(s))) ...[
            const SizedBox(height: 8),
            OutlineBtn(label: 'نشاط للحلقة', icon: Icons.celebration_outlined, onPressed: () => _circleActivity(students)),
          ],
          const SizedBox(height: 10),
          if (students.isEmpty) const AsyncBody.empty('لا طلاب مسجلون في الحلقة في هذا اليوم'),
          for (var i = 0; i < students.length; i++)
            _StudentRow(
              student: students[i],
              alt: i.isOdd,
              status: _statusOf(students[i]),
              onState: () => showEnrollmentStateSheet(context, ref, circleId: widget.circleId, student: students[i]),
              enabled: !closed,
              onStatus: (st) => _tapStatus(students[i], st),
              activitySelected: !_pending.containsKey(students[i]['student_id']) && ((students[i]['attendance'] as Map?)?['activity'] as String?) != null,
              onActivity: () => _studentActivity(students, students[i]),
              isCourse: type == 'course',
              onRecord: () => type == 'course'
                  ? _openNote(students, students[i])
                  : _openWork(students, students[i]['student_id'] as String),
              // الدورة ذات الكتاب (D142): القراءة من صفحة إلى صفحة في شاشة الرصد نفسها
              onBook: type == 'course' && hasBook(students[i]) ? () => _openWork(students, students[i]['student_id'] as String) : null,
            ),
        ],
      ),
    );
  }

  /// spec/101 (D245): الحلقة الأسبوعية — سجل واحد لكل طالب للأسبوع: عدد أيام الحضور والغياب، ثم رصد الإنجاز بالمدى.
  Widget _weekBody(Map<String, dynamic> d, Map<String, dynamic> week) {
    final circle = d['circle'] as Map<String, dynamic>;
    final students = _students(d);
    final type = circle['type'] as String? ?? 'hifz';
    final isCourse = type == 'course';
    final closed = d['closed'] == true;
    final maxDays = (week['scheduled_days'] as num?)?.toInt() ?? 0;
    final days = maxDays > 0 ? maxDays : 7;
    final done = students.where((s) => _weekOf(s) != null).length;
    final start = arabicDay(parseDate(week['start'])!);
    final end = arabicDay(parseDate(week['end'])!);
    return RefreshIndicator(
      color: Brand.gold,
      onRefresh: () => ref.read(syncProvider.notifier).syncNow(force: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          CardBox(
            stripe: kindStripe(type),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('من $start إلى $end', style: const TextStyle(color: Brand.goldText, fontSize: 13, fontWeight: FontWeight.w500)),
                    Text(circle['name'] as String? ?? '', style: Theme.of(context).textTheme.titleLarge),
                  ]),
                ),
                KindTag(type),
              ]),
              const SizedBox(height: 10),
              Text('سُجّل أسبوع $done من ${students.length} · أيام الحلقة في الأسبوع $days',
                  style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
              Text(week['last_week_end'] == null ? 'أول أسبوع يُسجَّل لهذه الحلقة' : 'آخر أسبوع سابق انتهى في ${week['last_week_end']}',
                  style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
            ]),
          ),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(child: Text('حضور الأسبوع', style: Theme.of(context).textTheme.titleMedium)),
            if (!closed && students.isNotEmpty)
              OutlineBtn(
                label: 'حضور كامل للجميع',
                icon: Icons.done_all,
                onPressed: () => setState(() {
                  for (final s in students.where((s) => isRegularEnrollment(s) && _weekOf(s) == null)) {
                    _pendingWeek[s['student_id'] as String] = (days, 0);
                  }
                }),
              ),
          ]),
          const SizedBox(height: 10),
          if (students.isEmpty) const AsyncBody.empty('لا طلاب مسجلون في الحلقة'),
          for (var i = 0; i < students.length; i++)
            _WeekRow(
              student: students[i],
              alt: i.isOdd,
              week: _weekOf(students[i]),
              unsaved: _pendingWeek.containsKey(students[i]['student_id']),
              // تعديل D244 (مراجعة 2): المتوقف والمنقطع لا يُسجَّل لهم أسبوع ولا رصد
              enabled: !closed && !isAttendanceBlocked(students[i]),
              isCourse: isCourse,
              onEdit: () => _editWeek(students[i], days),
              onState: () => showEnrollmentStateSheet(context, ref, circleId: widget.circleId, student: students[i]),
              onRecord: isCourse && !hasBook(students[i])
                  ? null
                  : () async {
                      if (!await _saveWeek(week['end'] as String)) return;
                      if (mounted) await context.push('/circle/${widget.circleId}/work/${students[i]['student_id']}');
                    },
            ),
        ],
      ),
    );
  }
}

class _WeekRow extends StatelessWidget {
  const _WeekRow({
    required this.student,
    required this.alt,
    required this.week,
    required this.unsaved,
    required this.enabled,
    required this.isCourse,
    required this.onEdit,
    this.onRecord,
    this.onState,
  });
  final Map<String, dynamic> student;
  final bool alt;
  final (int, int)? week;
  final bool unsaved;
  final bool enabled;
  final bool isCourse;
  final VoidCallback onEdit;
  final VoidCallback? onRecord;
  final VoidCallback? onState;

  @override
  Widget build(BuildContext context) {
    final name = student['name'] as String? ?? '';
    final works = (student['work'] as List?)?.length ?? 0;
    final pendingSync = (student['weekly'] as Map?)?['pending'] == true ||
        ((student['work'] as List?) ?? const []).any((w) => (w as Map)['pending'] == true);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: alt ? Brand.navyLight : Brand.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Brand.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Initials(name, size: 40),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: Brand.ink)),
              Text(programLine(student, circleType: isCourse ? 'course' : null), style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
              EnrollmentStateTag(student),
              _StudentSync(student,pendingSync),
            ]),
          ),
          if (onState != null) IconButton(tooltip: 'تغيير حالة التسجيل', icon: const Icon(Icons.more_vert, color: Brand.navy), onPressed: onState),
          if (works > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: StatusColors.ok.bg, borderRadius: BorderRadius.circular(99)),
              child: Text('رُصد $works', style: TextStyle(color: StatusColors.ok.fg, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
        ]),
        const SizedBox(height: 10),
        InkWell(
          onTap: enabled ? onEdit : null,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: week == null ? Brand.white : Brand.goldSoft,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: week == null ? Brand.line : Brand.goldLight),
            ),
            child: Row(children: [
              const Icon(Icons.event_available_outlined, size: 20, color: Brand.goldText),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  week == null ? 'سجّل أيام الحضور والغياب' : 'حضر ${week!.$1} · غاب ${week!.$2}${unsaved ? ' (غير محفوظ)' : ''}',
                  style: TextStyle(color: week == null ? Brand.inkMuted : Brand.navy, fontWeight: FontWeight.w700),
                ),
              ),
              const Icon(Icons.edit_outlined, size: 18, color: Brand.navy),
            ]),
          ),
        ),
        if (isAttendanceBlocked(student)) const BlockedHint(),
        if (enabled && onRecord != null) ...[
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: onRecord,
              style: TextButton.styleFrom(
                foregroundColor: Brand.goldText,
                backgroundColor: Brand.goldSoft,
                minimumSize: const Size(0, 40),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: Icon(isCourse ? Icons.menu_book_outlined : Icons.edit_note, size: 20),
              label: Text(isCourse ? 'القراءة من الكتاب' : 'رصد إنجاز الأسبوع', style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ]),
    );
  }
}

class _StudentRow extends StatelessWidget {
  const _StudentRow({
    required this.student,
    required this.alt,
    required this.status,
    required this.enabled,
    required this.onStatus,
    required this.onRecord,
    this.isCourse = false,
    this.onBook,
    this.onState,
    this.activitySelected = false,
    this.onActivity,
  });

  /// D246: للطالب نشاط اليوم (ولم يُغيَّر حضوره هنا)
  final bool activitySelected;
  final VoidCallback? onActivity;
  final Map<String, dynamic> student;
  final bool alt;
  final String? status;
  final bool enabled;
  final ValueChanged<String> onStatus;
  final VoidCallback onRecord;
  final bool isCourse;
  final VoidCallback? onBook;
  final VoidCallback? onState;

  @override
  Widget build(BuildContext context) {
    final name = student['name'] as String? ?? '';
    final works = isCourse && onBook == null ? 0 : (student['work'] as List?)?.length ?? 0;
    final String? note = isCourse ? ((student['attendance'] as Map?)?['note'] as String?) : null;
    // D244: المتوقف إجازةً والمنقطع لا حضور لهما ولا رصد (والخادم يتخطى حضورهما)
    final blocked = isAttendanceBlocked(student);
    final canRecord = status == 'present' && !activitySelected && !blocked;
    final activity = (student['attendance'] as Map?)?['activity'] as String?;
    final pendingSync = (student['attendance'] as Map?)?['pending'] == true ||
        ((student['work'] as List?) ?? const []).any((w) => (w as Map)['pending'] == true);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: alt ? Brand.navyLight : Brand.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Brand.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Initials(name, size: 40),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: Brand.ink)),
              Text(programLine(student, circleType: isCourse ? 'course' : null),
                  style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
              if (note != null && note.isNotEmpty)
                Text('ملاحظة: $note',
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.navy, fontSize: 13)),
              if (activitySelected && activity != null)
                Text('النشاط: $activity',
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.goldText, fontSize: 13, fontWeight: FontWeight.w700)),
              EnrollmentStateTag(student),
              _StudentSync(student,pendingSync),
            ]),
          ),
          if (onState != null)
            IconButton(
              tooltip: 'تغيير حالة التسجيل',
              icon: const Icon(Icons.more_vert, color: Brand.navy),
              onPressed: onState,
            ),
          if (works > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: StatusColors.ok.bg, borderRadius: BorderRadius.circular(99)),
              child: Text('رُصد $works', style: TextStyle(color: StatusColors.ok.fg, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
        ]),
        const SizedBox(height: 10),
        if (blocked)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(isIntermittent(student) ? 'اضغط «حاضر» لإعادته «مسجّلاً»' : 'غيّر الحالة إلى «مسجّل» لتسجيل حضوره', style: TextStyle(color: Brand.goldText, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        Row(children: [
          for (final e in attendanceLabels.entries)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: _StatusChip(
                  label: e.value,
                  color: statusColor(e.key),
                  selected: status == e.key && !activitySelected && !blocked,
                  // المتقطّع: «حاضر» وحده متاح، ويسأل عن إعادته «مسجّلاً» (قرار المالك 2026-12-08)
                  onTap: enabled && (!blocked || (e.key == 'present' && isIntermittent(student))) ? () => onStatus(e.key) : null,
                ),
              ),
            ),
          // D246: «نشاط»: الطالب حاضر، ومربع نص للنشاط بدل رصد الأداء
          if (onActivity != null)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: _StatusChip(
                  label: 'نشاط',
                  color: StatusColors.info,
                  selected: activitySelected && !blocked,
                  onTap: enabled && !blocked ? onActivity : null,
                ),
              ),
            ),
        ]),
        if (canRecord && enabled) ...[
          const SizedBox(height: 8),
          Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 6, children: [
            if (onBook != null)
              TextButton.icon(
                onPressed: onBook,
                style: TextButton.styleFrom(
                  foregroundColor: Brand.navy,
                  backgroundColor: Brand.navyLight,
                  minimumSize: const Size(0, 40),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.menu_book_outlined, size: 20),
                label: const Text('القراءة من الكتاب', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            TextButton.icon(
              onPressed: onRecord,
              style: TextButton.styleFrom(
                foregroundColor: Brand.goldText,
                backgroundColor: Brand.goldSoft,
                minimumSize: const Size(0, 40),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: Icon(isCourse ? Icons.sticky_note_2_outlined : Icons.edit_note, size: 20),
              label: Text(isCourse ? 'ملاحظة المعلم' : 'رصد الأداء', style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ]),
        ],
      ]),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.color, required this.selected, required this.onTap});
  final String label;
  final StatusColor color;
  final bool selected;
  final VoidCallback? onTap;

  /// معطَّل (المتوقف إجازةً والمنقطع D244، أو يوم مغلق): باهت بخلفية الورق فلا يبدو قابلاً للضغط
  bool get disabled => onTap == null;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: disabled ? 0.45 : 1,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? color.fg : disabled ? Brand.paper : Brand.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: selected ? color.fg : Brand.line),
            ),
            child: Text(label,
                style: TextStyle(
                  color: selected ? Brand.white : Brand.inkMuted,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 14,
                )),
          ),
        ),
      );
}

class _StudentSync extends ConsumerWidget {
  const _StudentSync(this.student,this.pending);
  final Map<String,dynamic> student;
  final bool pending;
  @override
  Widget build(BuildContext context,WidgetRef ref){
    if(student['sync_review']==true){
      return InkWell(onTap:()=>context.push('/sync'),child:Text('تحتاج مراجعة',style:TextStyle(color:StatusColors.bad.fg)));
    }
    if(pending || student['state_pending']==true){
      if(ref.watch(syncProvider.select((s)=>s.syncing)))return Text('جارٍ المزامنة',style:TextStyle(color:StatusColors.info.fg));
      return const PendingTag();
    }
    if(student['attendance']!=null || student['weekly']!=null || (student['work'] as List?)?.isNotEmpty==true){
      return Text('تمت المزامنة',style:TextStyle(fontSize:12,color:StatusColors.ok.fg));
    }
    return const SizedBox.shrink();
  }
}
