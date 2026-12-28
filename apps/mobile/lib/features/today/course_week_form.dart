import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/course_week.dart';
import '../../core/errors.dart';
import '../../core/offline_actions.dart';
import '../../core/quran.dart';
import '../../core/sync.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../../widgets/enrollment_state.dart';

const _tones = {'present': StatusColors.ok, 'partial': StatusColors.warn, 'absent': StatusColors.bad};

/// أسبوع الدورة (D296، كـ CourseWeekForm في الويب): المنجز وسورة الدورة وعدد اللقاءات مرة واحدة، ثم حضور كل طالب:
/// حاضر، أو جزئي (حضر كذا من لقاءات الأسبوع)، أو غائب. تُحفظ كلها معاً على الجهاز وتُرسل عند الاتصال.
class CourseWeekForm extends ConsumerStatefulWidget {
  const CourseWeekForm({super.key, required this.circleId, required this.day, required this.students, required this.onDirty, this.onBook});
  final String circleId;

  /// شكل LocalViews.circleDay وفيه week.course
  final Map<String, dynamic> day;
  final List<Map<String, dynamic>> students;
  final ValueChanged<bool> onDirty;

  /// القراءة من كتاب الدورة لطالب (D142)؛ null = لا كتاب
  final void Function(Map<String, dynamic> student)? onBook;

  @override
  ConsumerState<CourseWeekForm> createState() => _CourseWeekFormState();
}

class _CourseWeekFormState extends ConsumerState<CourseWeekForm> {
  final _lessons = TextEditingController();
  final _sessions = TextEditingController();
  int? _surah;
  final Map<String, WeekMark> _marks = {};
  final Map<String, String> _notes = {};
  bool _dirty = false;
  bool _busy = false;
  String? _error;

  Map<String, dynamic> get _week => (widget.day['week'] as Map).cast<String, dynamic>();
  Map<String, dynamic> get _course => (_week['course'] as Map).cast<String, dynamic>();
  List<Map<String, dynamic>> get _eligible => widget.students.where((s) => !isAttendanceBlocked(s)).toList();
  int? get _count {
    final n = int.tryParse(_sessions.text.trim());
    return n != null && n >= 1 && n <= 7 ? n : null;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CourseWeekForm old) {
    super.didUpdateWidget(old);
    // لقطة جديدة لا تمحو ما كتبه المعلم ولم يحفظه
    if (!_dirty) _load();
  }

  @override
  void dispose() {
    _lessons.dispose();
    _sessions.dispose();
    super.dispose();
  }

  void _load() {
    final record = (_course['record'] as Map?)?.cast<String, dynamic>();
    _lessons.text = record?['lessons'] as String? ?? '';
    _surah = ((record == null ? _course['previous_surah'] : record['current_surah']) as num?)?.toInt();
    final used = widget.students.fold<int>(0, (n, s) {
      final w = s['weekly'] as Map?;
      final t = ((w?['days_present'] as num?)?.toInt() ?? 0) + ((w?['days_absent'] as num?)?.toInt() ?? 0);
      return t > n ? t : n;
    });
    _sessions.text = '${record?['sessions_count'] ?? (used > 0 ? used : _course['sessions_default'])}';
    _marks.clear();
    _notes.clear();
    for (final s in widget.students) {
      final id = s['student_id'] as String;
      final m = markOf(s['weekly'] as Map?);
      if (m != null) _marks[id] = m;
      final note = (s['weekly'] as Map?)?['note'] as String?;
      if (note != null) _notes[id] = note;
    }
  }

  void _change(VoidCallback f) {
    setState(() {
      f();
      _error = null;
      _dirty = true;
    });
    widget.onDirty(true);
  }

  Future<bool> _save() async {
    final n = _count;
    final eligible = _eligible;
    final error = courseWeekError(
      lessons: _lessons.text,
      sessions: n,
      remaining: [for (final s in eligible) if (countsOf(_marks[s['student_id']], n) == null) s['name'] as String? ?? ''],
    );
    if (error != null) {
      setState(() => _error = error);
      return false;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(offlineActionsProvider).saveCourseWeek(
        circleId: widget.circleId,
        weekEnd: _course['end'] as String,
        lessons: _lessons.text,
        surah: _course['has_surah'] == true ? _surah : null,
        sessions: n!,
        items: [
          for (final s in eligible)
            () {
              final id = s['student_id'] as String;
              final c = countsOf(_marks[id], n)!;
              final note = _notes[id]?.trim() ?? '';
              return (studentId: id, present: c.present, absent: c.absent, note: note.isEmpty ? null : note);
            }(),
        ],
      );
      _dirty = false;
      widget.onDirty(false);
      if (mounted) showToast(context, 'حُفظ أسبوع الدورة');
      return true;
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _note(Map<String, dynamic> s) async {
    final id = s['student_id'] as String;
    final ctl = TextEditingController(text: _notes[id] ?? '');
    final text = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('ملاحظة المعلم · ${s['name']}'),
        content: TextField(controller: ctl, autofocus: true, maxLines: 3, maxLength: 500),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('تراجع')),
          TextButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: const Text('تم')),
        ],
      ),
    );
    if (text != null && mounted) _change(() => _notes[id] = text);
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t, style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
      );

  @override
  Widget build(BuildContext context) {
    final circle = (widget.day['circle'] as Map).cast<String, dynamic>();
    final course = _course;
    final eligible = _eligible;
    final n = _count;
    final open = course['open'] == true;
    final canEdit = course['can_edit'] == true && widget.day['closed'] != true;
    final remaining = eligible.where((s) => countsOf(_marks[s['student_id']], n) == null).length;
    final record = course['record'] as Map?;
    return RefreshIndicator(
      color: Brand.gold,
      onRefresh: () => ref.read(syncProvider.notifier).syncNow(force: true),
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), children: [
        CardBox(
          stripe: kindStripe('course'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('من ${arabicDay(parseDate(_week['start'])!)} إلى ${arabicDay(parseDate(_week['end'])!)}',
                      style: const TextStyle(color: Brand.goldText, fontSize: 13, fontWeight: FontWeight.w500)),
                  Text(circle['name'] as String? ?? '', style: Theme.of(context).textTheme.titleLarge),
                ]),
              ),
              const KindTag('course'),
            ]),
            if (course['recorded'] == true && course['next_due'] != null) ...[
              const SizedBox(height: 8),
              Text('سُجّل هذا الأسبوع. موعد الأسبوع التالي ${arabicDay(parseDate(course['next_due'])!)}', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
            ],
            if (record?['pending'] == true) const PendingTag(),
          ]),
        ),
        const SizedBox(height: 14),
        if (!open)
          CardBox(
            color: Brand.navyLight,
            child: Text('لم يحن موعد تسجيل الأسبوع. موعده ${arabicDay(parseDate(course['next_due'])!)}', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
          )
        else if (widget.students.isEmpty)
          const AsyncBody.empty('لا طلاب مسجلون في الدورة')
        else ...[
          if (!canEdit) ...[
            const CardBox(color: Brand.navyLight, child: Text('تعديل هذا الأسبوع للإدارة فقط', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w700))),
            const SizedBox(height: 14),
          ],
          _label('الدروس المنجزة خلال الأسبوع'),
          TextField(
            key: const ValueKey('week-lessons'),
            controller: _lessons,
            enabled: canEdit,
            minLines: 2,
            maxLines: 5,
            maxLength: 2000,
            decoration: const InputDecoration(counterText: ''),
            onChanged: (_) => _change(() {}),
          ),
          const SizedBox(height: 12),
          if (course['has_surah'] == true) ...[
            _label('سورة الدورة الحالية'),
            DropdownButtonFormField<int?>(
              key: ValueKey('week-surah-$_surah'),
              initialValue: _surah,
              isExpanded: true,
              menuMaxHeight: 420,
              items: [
                const DropdownMenuItem<int?>(value: null, child: Text('لم تُحدَّد')),
                for (final s in Quran.instance.surahs) DropdownMenuItem<int?>(value: s.number, child: Text('${s.number}. ${s.name}')),
              ],
              onChanged: canEdit ? (v) => _change(() => _surah = v) : null,
            ),
            const SizedBox(height: 12),
          ],
          _label('عدد لقاءات هذا الأسبوع'),
          TextField(
            key: const ValueKey('week-sessions'),
            controller: _sessions,
            enabled: canEdit,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(1)],
            decoration: const InputDecoration(hintText: 'من 1 إلى 7'),
            onChanged: (_) => _change(() {}),
          ),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('حضور الطلاب', style: Theme.of(context).textTheme.titleMedium),
                Text(remaining > 0 ? 'بقي $remaining من ${eligible.length}' : 'حُدّد حضور الجميع (${eligible.length})', style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
              ]),
            ),
            if (canEdit && eligible.isNotEmpty)
              OutlineBtn(
                label: 'الجميع حضور',
                icon: Icons.done_all,
                onPressed: () => _change(() {
                  for (final s in eligible) {
                    _marks[s['student_id'] as String] = (status: 'present', attended: 0);
                  }
                }),
              ),
          ]),
          const SizedBox(height: 10),
          for (var i = 0; i < widget.students.length; i++) _row(widget.students[i], i.isOdd, n, canEdit),
          if (_error != null)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700))),
          const SizedBox(height: 6),
          PrimaryButton(
            label: course['recorded'] == true ? 'حفظ التعديل' : 'حفظ الأسبوع',
            busy: _busy,
            onPressed: canEdit && eligible.isNotEmpty && (_dirty || course['recorded'] != true) ? _save : null,
          ),
        ],
      ]),
    );
  }

  Widget _row(Map<String, dynamic> s, bool alt, int? n, bool canEdit) {
    final id = s['student_id'] as String;
    final name = s['name'] as String? ?? '';
    final blocked = isAttendanceBlocked(s);
    final m = _marks[id];
    final note = _notes[id] ?? '';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: alt ? Brand.navyLight : Brand.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: Brand.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Initials(name, size: 38),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: Brand.ink)),
              EnrollmentStateTag(s),
            ]),
          ),
          IconButton(
            tooltip: 'تغيير حالة التسجيل',
            icon: const Icon(Icons.more_vert, color: Brand.navy),
            onPressed: () => showEnrollmentStateSheet(context, ref, circleId: widget.circleId, student: s),
          ),
        ]),
        if (blocked)
          const BlockedHint()
        else ...[
          const SizedBox(height: 8),
          Row(children: [
            for (final e in weekStatuses.entries) ...[
              if (e.key != weekStatuses.keys.first) const SizedBox(width: 8),
              Expanded(child: _choice(id, e.key, e.value, m, n, canEdit)),
            ],
          ]),
          if (m?.status == 'partial' && n != null && n >= 2) ...[
            const SizedBox(height: 8),
            Row(children: [
              const Text('حضر', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
              const SizedBox(width: 10),
              SizedBox(
                width: 90,
                child: DropdownButtonFormField<int>(
                  key: ValueKey('attended-$id-${m!.attended}-$n'),
                  initialValue: m.attended < n ? m.attended : null,
                  items: [for (var i = 1; i < n; i++) DropdownMenuItem(value: i, child: Text('$i'))],
                  onChanged: canEdit ? (v) => _change(() => _marks[id] = (status: 'partial', attended: v ?? 1)) : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text('من $n لقاءات هذا الأسبوع', style: const TextStyle(color: Brand.navy))),
            ]),
          ],
          Wrap(alignment: WrapAlignment.end, children: [
            TextButton.icon(
              onPressed: canEdit ? () => _note(s) : null,
              style: TextButton.styleFrom(foregroundColor: Brand.goldText),
              icon: const Icon(Icons.sticky_note_2_outlined, size: 18),
              label: Text(note.isEmpty ? 'ملاحظة' : note, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            if (widget.onBook != null && (s['program_info'] as Map?)?['measure'] == 'book')
              TextButton.icon(
                onPressed: () async {
                  if (_dirty && !await _save()) return;
                  widget.onBook!(s);
                },
                style: TextButton.styleFrom(foregroundColor: Brand.goldText),
                icon: const Icon(Icons.menu_book_outlined, size: 18),
                label: const Text('القراءة من الكتاب'),
              ),
          ]),
        ],
      ]),
    );
  }

  Widget _choice(String id, String status, String label, WeekMark? m, int? n, bool canEdit) {
    final on = m?.status == status;
    final tone = _tones[status]!;
    // الجزئي حين تكون لقاءات الأسبوع 2 فأكثر
    final enabled = canEdit && (status != 'partial' || (n ?? 0) >= 2);
    return Semantics(
      button: true,
      selected: on,
      child: InkWell(
        key: ValueKey('$status-$id'),
        borderRadius: BorderRadius.circular(10),
        onTap: enabled
            ? () => _change(() {
                  final kept = m?.attended ?? 0;
                  _marks[id] = (status: status, attended: status != 'partial' ? 0 : (kept >= 1 && kept < n! ? kept : n! - 1));
                })
            : null,
        child: Opacity(
          opacity: enabled || on ? 1 : 0.5,
          child: Container(
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? tone.bg : Brand.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: on ? tone.bd : Brand.line, width: 1.5),
            ),
            child: Text(label, style: TextStyle(color: on ? tone.fg : Brand.inkMuted, fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }
}
