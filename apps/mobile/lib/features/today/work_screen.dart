import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/offline_actions.dart';
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../core/quran.dart';
import '../../data/api.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import 'circle_screen.dart';

/// «رصد الطالب» (51 §4.3). القواعد كلها في الخادم (D53، D54، D55، D104، D128)؛ الشاشة تعرض وترسل.
/// - برنامج القرآن: حفظ جديد، مراجعة، واجب؛ والموضع اختياري، والصفحات مقترحة من الآيات وقابلة للتعديل.
/// - برنامج الكتاب: قراءة من صفحة إلى صفحة.  - برنامج الصفحات: تثبيت بعدد الصفحات.
class WorkScreen extends ConsumerStatefulWidget {
  const WorkScreen({super.key, required this.circleId, required this.studentId});
  final String circleId;
  final String studentId;

  @override
  ConsumerState<WorkScreen> createState() => _WorkScreenState();
}

class _WorkScreenState extends ConsumerState<WorkScreen> {
  String _kind = 'new_memorization';
  double _pages = 1;
  int? _surah;
  int? _endSurah;
  final _from = TextEditingController();
  final _to = TextEditingController();
  final _note = TextEditingController();
  bool _fulfill = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _from.addListener(_suggest);
    _to.addListener(_suggest);
  }

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    _note.dispose();
    super.dispose();
  }

  Quran get _q => Quran.instance;

  ({int start, int end})? _range() {
    final s = _surah;
    if (s == null) return null;
    final a = _q.index(s, int.tryParse(_from.text) ?? 0);
    final b = _q.index(_endSurah ?? s, int.tryParse(_to.text) ?? 0);
    if (a == null || b == null || b < a) return null;
    return (start: a, end: b);
  }

  int? _suggestedQuarters;

  void _suggest() {
    final r = _range();
    setState(() => _suggestedQuarters = r == null ? null : _q.suggestQuarters(r.start, r.end));
  }

  String _measure(Map<String, dynamic> s) => (s['program_info'] as Map?)?['measure'] as String? ?? 'quran';

  /// طالب هذه الشاشة في دورة لها كتاب معتمد (D142)
  bool _courseBook(Map<String, dynamic> d) {
    final s = (d['students'] as List).cast<Map<String, dynamic>>().where((x) => x['student_id'] == widget.studentId).firstOrNull;
    return s != null && _measure(s) == 'book';
  }

  /// سجل واحد لكل نوع (حفظ، مراجعة، قراءة، تثبيت) للطالب في اليوم (D69): نمنعه هنا بدل أن يُرفض عند الإرسال.
  void _checkNotDuplicate(Map<String, dynamic> student, String kind) {
    if (kind == 'new_assignment') return;
    final works = (student['work'] as List?)?.cast<Map>() ?? const [];
    if (works.any((w) => w['kind'] == kind)) {
      throw _FormError(ErrorDictionary.instance.messageFor('invalid_state', reason: 'work_already_recorded_today'));
    }
  }

  /// يُحفظ على الجهاز ويُرسل عند الاتصال (F2). إتمام الجزء يحسبه الخادم: التهنئة تظهر إن أُرسل الآن.
  Future<void> _save(Map<String, dynamic> student, List<Map<String, dynamic>> all, {required bool next}) async {
    final measure = _measure(student);
    final actions = ref.read(offlineActionsProvider);
    final date = ref.read(selectedYmdProvider);
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final before = (student['progress'] as Map?)?['current_juz'];
      if (measure == 'book') {
        final max = ((student['program_info'] as Map?)?['book_pages'] as num?)?.toInt() ?? 9999;
        final a = int.tryParse(_from.text);
        final b = int.tryParse(_to.text);
        if (a == null || b == null || a < 1 || b < a || b > max) {
          throw _FormError('اكتب صفحة البداية والنهاية بين 1 و$max، والنهاية لا تسبق البداية');
        }
        _checkNotDuplicate(student, 'reading');
        await actions.createWork(
          circleId: widget.circleId, date: date, studentId: widget.studentId, kind: 'reading',
          quarters: (b - a + 1) * 4.0, startIdx: a, endIdx: b, note: _note.text,
        );
      } else {
        final hasPos = _surah != null || _from.text.isNotEmpty || _to.text.isNotEmpty;
        final r = _range();
        if (hasPos && r == null) throw _FormError('أكمل الموضع: السورة وآية البداية والنهاية، والنهاية لا تسبق البداية');
        if (_pages <= 0) throw _FormError('المقدار يجب أن يكون أكبر من صفر');
        final kind = measure == 'pages' ? 'tathbeet' : _kind;
        _checkNotDuplicate(student, kind);
        final open = (student['open_assignments'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
        await actions.createWork(
          circleId: widget.circleId,
          date: date,
          studentId: widget.studentId,
          kind: kind,
          quarters: _pages * 4,
          startIdx: r?.start,
          endIdx: r?.end,
          note: _note.text,
          fulfills: _kind == 'new_memorization' && _fulfill && open.isNotEmpty ? open.first['id'] as String : null,
        );
      }
      // إن وُجد اتصال: نرسل الآن لنعرض إتمام الجزء من الخادم
      await ref.read(syncProvider.notifier).syncNow().timeout(const Duration(seconds: 8), onTimeout: () {});
      Object? after;
      try {
        final fresh = await ref.read(circleDayProvider(widget.circleId).future);
        after = ((fresh['students'] as List).cast<Map<String, dynamic>>().where((s) => s['student_id'] == widget.studentId).firstOrNull?['progress']
            as Map?)?['current_juz'];
      } catch (_) {}
      if (!mounted) return;
      if (before is num && after is num && after != before) {
        await _celebrate(before.toInt(), after.toInt());
      }
      if (!mounted) return;
      final synced = ref.read(syncProvider).queued == 0;
      showToast(context, synced ? 'تم حفظ رصد ${student['name']}' : 'حُفظ رصد ${student['name']} على الجهاز، ويُرسل عند الاتصال');
      _reset();
      if (next) {
        final nextId = _nextStudent(all);
        if (nextId != null) {
          context.pushReplacement('/circle/${widget.circleId}/work/$nextId');
        } else {
          context.pop();
        }
      }
    } on _FormError catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _nextStudent(List<Map<String, dynamic>> all) {
    final i = all.indexWhere((s) => s['student_id'] == widget.studentId);
    for (var j = i + 1; j < all.length; j++) {
      final st = (all[j]['attendance'] as Map?)?['status'];
      if (st == 'present' || st == 'late') return all[j]['student_id'] as String;
    }
    return null;
  }

  void _reset() {
    _from.clear();
    _to.clear();
    _note.clear();
    setState(() {
      _surah = null;
      _endSurah = null;
      _pages = 1;
      _suggestedQuarters = null;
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
        content: TextField(
          controller: reason,
          maxLength: 500,
          decoration: const InputDecoration(labelText: 'سبب الإلغاء'),
        ),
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
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    }
  }

  Future<void> _confirmJuz() async {
    try {
      // تأكيد الختم يحتاج اتصالاً (ليس من عمليات D10)
      await ref.read(apiProvider).confirmJuzCompletion(widget.studentId);
      await ref.read(syncProvider.notifier).syncNow(force: true);
      if (mounted) showToast(context, 'أُكّد إتمام الجزء');
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final day = ref.watch(circleDayProvider(widget.circleId));
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'رصد الطالب', onBack: () => context.pop()),
        Expanded(
          child: day.when(
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(circleDayProvider(widget.circleId))),
            data: (d) {
              final all = (d['students'] as List).cast<Map<String, dynamic>>();
              final s = all.where((x) => x['student_id'] == widget.studentId).firstOrNull;
              if (s == null) return const AsyncBody.empty('الطالب غير موجود في الحلقة لهذا اليوم');
              // الدورة: القراءة من كتابها المعتمد فقط (D142)، ولا حفظ ولا مراجعة
              if ((d['circle'] as Map?)?['type'] == 'course' && _measure(s) != 'book') {
                return const AsyncBody.empty('لم يُحدَّد كتاب لهذه الدورة؛ سجّل الحضور وملاحظة المعلم من شاشة الدورة');
              }
              return _form(s, all);
            },
          ),
        ),
      ]),
      bottomNavigationBar: day.value == null || ((day.value!['circle'] as Map?)?['type'] == 'course' && !_courseBook(day.value!))
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Builder(builder: (_) {
                  final all = (day.value!['students'] as List).cast<Map<String, dynamic>>();
                  final s = all.where((x) => x['student_id'] == widget.studentId).firstOrNull;
                  if (s == null) return const SizedBox.shrink();
                  return Row(children: [
                    Expanded(
                      flex: 2,
                      child: OutlineBtn(label: 'حفظ فقط', height: 56, onPressed: _busy ? null : () => _save(s, all, next: false)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 3,
                      child: PrimaryButton(label: 'حفظ والانتقال للتالي', busy: _busy, onPressed: () => _save(s, all, next: true)),
                    ),
                  ]);
                }),
              ),
            ),
    );
  }

  Widget _form(Map<String, dynamic> s, List<Map<String, dynamic>> all) {
    final measure = _measure(s);
    final progress = s['progress'] as Map<String, dynamic>?;
    final works = (s['work'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final open = (s['open_assignments'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final absent = !const ['present', 'late'].contains((s['attendance'] as Map?)?['status']);

    return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), children: [
      _ProgressCard(student: s),
      if (progress?['juz_completion_pending'] == true) ...[
        const SizedBox(height: 12),
        CardBox(
          color: Brand.goldSoft,
          child: Row(children: [
            const Icon(Icons.emoji_events_outlined, color: Brand.goldText),
            const SizedBox(width: 10),
            const Expanded(child: Text('اكتمل الجزء، ويلزم تأكيد ختمه', style: TextStyle(color: Brand.goldText))),
            TextButton(onPressed: _confirmJuz, child: const Text('تأكيد')),
          ]),
        ),
      ],
      if (absent) ...[
        const SizedBox(height: 12),
        _ErrorBox(ErrorDictionary.instance.messageFor('invalid_state', reason: 'student_absent_or_excused')),
      ],
      const SizedBox(height: 18),
      if (measure == 'quran') ...[
        const _Label('نوع العمل'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final k in const ['new_memorization', 'review', 'new_assignment'])
            ChoiceChip(
              label: Text(workKinds[k]!),
              selected: _kind == k,
              onSelected: (_) => setState(() => _kind = k),
              selectedColor: Brand.navy,
              labelStyle: TextStyle(color: _kind == k ? Brand.white : Brand.navy, fontWeight: FontWeight.w700),
              backgroundColor: Brand.white,
              side: const BorderSide(color: Brand.line),
              showCheckmark: false,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            ),
        ]),
        const SizedBox(height: 18),
        _positionInputs(),
        const SizedBox(height: 18),
        _pagesInput(),
        if (_kind == 'new_memorization' && open.isNotEmpty) ...[
          const SizedBox(height: 14),
          CardBox(
            child: Row(children: [
              const Icon(Icons.assignment_outlined, color: Brand.goldText),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('واجب مفتوح', style: TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                    'من ${arabicDay(parseDate(open.first['work_date'])!)} · ${formatPages(((open.first['quarters'] as num?) ?? 0) / 4)} صفحة',
                    style: const TextStyle(color: Brand.inkMuted, fontSize: 13),
                  ),
                  const Text('هذا الحفظ يُنجز الواجب', style: TextStyle(color: Brand.inkMuted, fontSize: 13)),
                ]),
              ),
              Switch(value: _fulfill, activeThumbColor: Brand.gold, onChanged: (v) => setState(() => _fulfill = v)),
            ]),
          ),
        ],
      ] else if (measure == 'book') ...[
        _Label('القراءة من كتاب «${(s['program_info'] as Map?)?['book_title'] ?? ''}»'),
        Row(children: [
          Expanded(child: _numField(_from, 'من صفحة')),
          const SizedBox(width: 10),
          Expanded(child: _numField(_to, 'إلى صفحة')),
        ]),
      ] else ...[
        const _Label('التثبيت'),
        _pagesInput(),
      ],
      const SizedBox(height: 18),
      const _Label('ملاحظة (اختياري)'),
      TextField(
        controller: _note,
        maxLines: 3,
        maxLength: 500,
        decoration: const InputDecoration(hintText: 'اكتب ملاحظة قصيرة عن أداء الطالب...'),
      ),
      if (_error != null) ...[const SizedBox(height: 8), _ErrorBox(_error!)],
      const SizedBox(height: 18),
      SectionHeading(
        kicker: 'سجل اليوم',
        title: 'الأعمال المرصودة',
        trailing: CountBadge(works.isEmpty ? 'لا شيء' : '${works.length}'),
      ),
      const SizedBox(height: 10),
      for (final w in works)
        Padding(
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
                  Text(_workTitle(w), style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                    [
                      if (w['kind'] != 'reading') _q.formatRange((w['start_idx'] as num?)?.toInt(), (w['end_idx'] as num?)?.toInt()),
                      hhmm(w['entered_at'] as String?),
                    ].whereType<String>().where((x) => x.isNotEmpty).join(' · '),
                    style: const TextStyle(color: Brand.inkMuted, fontSize: 13),
                  ),
                  if (w['pending'] == true) const PendingTag(),
                ]),
              ),
              IconButton(
                tooltip: 'إلغاء العمل',
                onPressed: () => _void(w),
                icon: Icon(Icons.delete_outline, color: StatusColors.bad.fg),
              ),
            ]),
          ),
        ),
    ]);
  }

  String _workTitle(Map<String, dynamic> w) {
    final kind = workKinds[w['kind']] ?? '';
    if (w['kind'] == 'reading') return '$kind · من صفحة ${w['start_idx']} إلى ${w['end_idx']}';
    return '$kind · ${formatPages(((w['quarters'] as num?) ?? 0) / 4)} صفحة';
  }

  Widget _numField(TextEditingController c, String label) => TextField(
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: label),
      );

  Widget _positionInputs() {
    final surahs = _q.surahs;
    DropdownMenuItem<int> item(Surah s) => DropdownMenuItem(value: s.number, child: Text('${s.number}. ${s.name}'));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const _Label('الموضع القرآني (اختياري)'),
      DropdownButtonFormField<int>(
        initialValue: _surah,
        isExpanded: true,
        menuMaxHeight: 420,
        decoration: const InputDecoration(labelText: 'السورة'),
        items: [for (final s in surahs) item(s)],
        onChanged: (v) {
          setState(() {
            _surah = v;
            if (_endSurah != null && v != null && _endSurah! < v) _endSurah = null;
          });
          _suggest();
        },
      ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: _numField(_from, 'من آية')),
        const SizedBox(width: 10),
        Expanded(child: _numField(_to, 'إلى آية')),
      ]),
      if (_surah != null) ...[
        const SizedBox(height: 10),
        DropdownButtonFormField<int>(
          initialValue: _endSurah,
          isExpanded: true,
          menuMaxHeight: 420,
          decoration: const InputDecoration(labelText: 'سورة النهاية (إن امتد النطاق)'),
          items: [
            const DropdownMenuItem<int>(value: null, child: Text('نفس السورة')),
            for (final s in surahs.where((s) => s.number > _surah!)) item(s),
          ],
          onChanged: (v) {
            setState(() => _endSurah = v);
            _suggest();
          },
        ),
      ],
    ]);
  }

  Widget _pagesInput() {
    final suggested = _suggestedQuarters == null ? null : _suggestedQuarters! / 4;
    return CardBox(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          _StepBtn(icon: Icons.remove, onTap: () => setState(() => _pages = (_pages - 0.25).clamp(0.25, 100))),
          Expanded(
            child: Column(children: [
              Text(formatPages(_pages), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: Brand.navy)),
              const Text('صفحة', style: TextStyle(color: Brand.inkMuted)),
            ]),
          ),
          _StepBtn(icon: Icons.add, onTap: () => setState(() => _pages = (_pages + 0.25).clamp(0.25, 100))),
        ]),
        const SizedBox(height: 12),
        Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
          for (final n in const [0.25, 0.5, 0.75, 1.0, 1.5, 2.0])
            ChoiceChip(
              label: Text(formatPages(n)),
              selected: _pages == n,
              onSelected: (_) => setState(() => _pages = n),
              selectedColor: Brand.goldSoft,
              backgroundColor: Brand.white,
              side: BorderSide(color: _pages == n ? Brand.gold : Brand.line),
              showCheckmark: false,
              labelStyle: TextStyle(color: _pages == n ? Brand.goldText : Brand.navy, fontWeight: FontWeight.w700),
            ),
        ]),
        if (suggested != null) ...[
          const SizedBox(height: 12),
          Row(children: [
            const Icon(Icons.menu_book_outlined, size: 17, color: Brand.goldText),
            const SizedBox(width: 6),
            Expanded(
              child: Text('المقترح من الآيات: ${formatPages(suggested)} صفحة',
                  style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w500)),
            ),
            TextButton(onPressed: () => setState(() => _pages = suggested), child: const Text('استخدام المقترح')),
          ]),
        ],
      ]),
    );
  }
}

class _FormError implements Exception {
  _FormError(this.message);
  final String message;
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
        decoration: BoxDecoration(
          color: StatusColors.bad.bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: StatusColors.bad.bd),
        ),
        child: Text(text, style: TextStyle(color: StatusColors.bad.fg)),
      );
}

class _StepBtn extends StatelessWidget {
  const _StepBtn({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(color: Brand.navyLight, borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, color: Brand.navy),
        ),
      );
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.student});
  final Map<String, dynamic> student;

  @override
  Widget build(BuildContext context) {
    final name = student['name'] as String? ?? '';
    final p = student['progress'] as Map<String, dynamic>?;
    final pp = student['program_progress'] as Map<String, dynamic>?;
    final measure = (student['program_info'] as Map?)?['measure'] as String? ?? 'quran';
    double? ratio;
    String sub = programLine(student);
    if (measure == 'quran' && p?['current_juz'] != null) {
      final q = (p!['quarters_in_current_juz'] as num?) ?? 0;
      final limit = (p['juz_limit_quarters'] as num?) ?? 80;
      ratio = limit == 0 ? 0 : q / limit;
      sub = 'الجزء ${p['current_juz']} · ${formatPages(q / 4)} من ${formatPages(limit / 4)} صفحة';
    } else if (pp?['percent'] != null) {
      ratio = ((pp!['percent'] as num) / 100).toDouble();
      sub = '${programLine(student)} · ${pp['pages_done'] ?? 0} من ${pp['total_pages'] ?? '-'} صفحة';
    }
    return CardBox(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Initials(name, size: 52, gold: true),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: Theme.of(context).textTheme.titleMedium),
              Text(sub, style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
            ]),
          ),
          if (ratio != null)
            Text('${(ratio * 100).round()}%', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700, fontSize: 18)),
        ]),
        if (ratio != null) ...[const SizedBox(height: 12), GoldProgress(ratio)],
      ]),
    );
  }
}
