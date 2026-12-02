import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/offline_actions.dart';
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../data/api.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../../widgets/enrollment_state.dart';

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
  /// تعديلات لم تُحفظ بعد: معرّف الطالب ← الحالة
  final Map<String, String> _pending = {};
  bool _saving = false;

  String? _statusOf(Map<String, dynamic> s) =>
      _pending[s['student_id']] ?? (s['attendance'] as Map?)?['status'] as String?;

  void _setPending(String studentId, String status) => setState(() => _pending[studentId] = status);

  /// يُحفظ على الجهاز فوراً ويُرسل عند الاتصال (F2). الإصدار المقروء يُرسل معه، فتعديل غيرك بعده يعود تعارضاً
  /// يُعرض عليك في «العمليات المعلّقة» (ف-4). والملاحظة المحفوظة تُرسل مع الحالة لأن الخادم يستبدلها معها.
  Future<bool> _save(List<Map<String, dynamic>> students) async {
    if (_pending.isEmpty) return true;
    setState(() => _saving = true);
    try {
      final notes = {
        for (final s in students) s['student_id'] as String: (s['attendance'] as Map?)?['note'] as String?,
      };
      final items = [
        for (final e in _pending.entries) (studentId: e.key, status: e.value, note: notes[e.key], withNote: true),
      ];
      await ref.read(offlineActionsProvider).saveAttendance(widget.circleId, ref.read(selectedYmdProvider), items);
      final n = items.length;
      _pending.clear();
      if (mounted) showToast(context, 'حُفظ حضور $n ${n == 1 ? 'طالب' : 'طلاب'}');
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

  Future<void> _openWork(List<Map<String, dynamic>> students, String studentId) async {
    // الرصد يشترط حضوراً محفوظاً في الخادم: نحفظ المعلّق أولاً
    if (!await _save(students)) return;
    if (mounted) await context.push('/circle/${widget.circleId}/work/$studentId');
  }

  @override
  Widget build(BuildContext context) {
    final day = ref.watch(circleDayProvider(widget.circleId));
    return PopScope(
      canPop: _pending.isEmpty,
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
          context.pop();
        }
      },
      child: Scaffold(
        body: Column(children: [
          AppHeader(title: 'الحلقة اليوم', onBack: () => Navigator.maybePop(context)),
          Expanded(
            child: day.when(
              loading: () => const AsyncBody.loading(),
              error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(circleDayProvider(widget.circleId))),
              data: _body,
            ),
          ),
        ]),
        bottomNavigationBar: day.value == null || (day.value!['students'] as List).isEmpty || day.value!['closed'] == true
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: PrimaryButton(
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
    final circle = d['circle'] as Map<String, dynamic>;
    final students = _students(d);
    final type = circle['type'] as String? ?? 'hifz';

    if (d['attendance_required'] == true) {
      return const AsyncBody.empty('أقرّ حضورك أولاً من الرئيسية لتظهر أسماء الطلاب');
    }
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
          const SizedBox(height: 10),
          if (students.isEmpty) const AsyncBody.empty('لا طلاب مسجلون في الحلقة في هذا اليوم'),
          for (var i = 0; i < students.length; i++)
            _StudentRow(
              student: students[i],
              alt: i.isOdd,
              status: _statusOf(students[i]),
              onState: () => showEnrollmentStateSheet(context, ref, circleId: widget.circleId, student: students[i]),
              enabled: !closed,
              onStatus: (st) => _setPending(students[i]['student_id'] as String, st),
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
  });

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
    final canRecord = status == 'present';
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
              EnrollmentStateTag(student),
              if (pendingSync || student['state_pending'] == true) const PendingTag(),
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
        Row(children: [
          for (final e in attendanceLabels.entries)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: _StatusChip(
                  label: e.value,
                  color: statusColor(e.key),
                  selected: status == e.key,
                  onTap: enabled ? () => onStatus(e.key) : null,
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

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? color.fg : Brand.white,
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
      );
}
