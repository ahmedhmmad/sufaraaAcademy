import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../data/api.dart' show TeacherApi;
import '../../data/outbox_op.dart' show ymd;
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import 'leaderboard_screen.dart' show hifzProgramsProvider;
import 'program_exam.dart';

/// «اختبار برنامج بلجنة» (spec/107) كنموذج الويب: المعلم يختار طلاب الحلقة وبرنامج كل منهم التالي وأعضاء اللجنة. يحتاج اتصالاً.
class ProgramExamCreateScreen extends ConsumerWidget {
  const ProgramExamCreateScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = ref.watch(syncProvider.select((s) => s.offline));
    final day = ref.watch(teacherDayProvider).value;
    final circles = [
      for (final c in ((day?['circles'] as List?) ?? const []).cast<Map<String, dynamic>>())
        if (c['type'] == 'hifz') {'id': c['id'], 'name': c['name']},
    ];
    final programs = ref.watch(hifzProgramsProvider).value ?? const [];
    final api = ref.watch(apiProvider);
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'اختبار برنامج بلجنة', onBack: () => context.pop()),
        Expanded(
          child: ProgramExamCreateForm(
            circles: circles,
            offline: offline,
            programName: {for (final p in programs) p['code'] as String: p['name'] as String? ?? ''},
            today: DateTime.now(),
            loadOptions: api.programExamOptions,
            create: (a) => api.createProgramExam(
              circleId: a.circleId,
              title: a.title,
              candidates: a.candidates,
              committee: a.committee,
              examDate: a.examDate,
              opId: a.opId,
            ),
            onCreated: (exam) {
              ref.invalidate(examsToScoreProvider);
              ref.read(syncProvider.notifier).syncNow(force: true);
              if (context.mounted) {
                showToast(context, 'أُنشئ الاختبار، ابدأ الرصد');
                context.pushReplacement('/exam/${exam['id']}');
              }
            },
          ),
        ),
      ]),
    );
  }
}

typedef ProgramExamArgs = ({
  String circleId,
  String title,
  List<Map<String, String>> candidates,
  List<String> committee,
  String examDate,
  String opId,
});

class ProgramExamCreateForm extends StatefulWidget {
  const ProgramExamCreateForm({
    super.key,
    required this.circles,
    required this.offline,
    required this.programName,
    required this.today,
    required this.loadOptions,
    required this.create,
    required this.onCreated,
  });

  final List<Map<String, dynamic>> circles;
  final bool offline;
  final Map<String, String> programName;
  final DateTime today;
  final Future<Map<String, dynamic>> Function(String circleId) loadOptions;
  final Future<Map<String, dynamic>> Function(ProgramExamArgs args) create;
  final void Function(Map<String, dynamic> exam) onCreated;

  @override
  State<ProgramExamCreateForm> createState() => _ProgramExamCreateFormState();
}

class _ProgramExamCreateFormState extends State<ProgramExamCreateForm> {
  final _opId = TeacherApi.newOpId();
  final _title = TextEditingController();
  String? _circleId;
  late DateTime _date = widget.today;
  Map<String, dynamic>? _options;
  List<({String id, String name, String program, String next})> _rows = [];
  final Set<String> _picked = {};
  final Set<String> _members = {};
  bool _loading = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  List<String> get _circlePrograms => ((_options?['circle'] as Map?)?['programs'] as List? ?? const []).cast<String>();
  List<Map<String, dynamic>> get _teachers => ((_options?['teachers'] as List?) ?? const []).cast<Map<String, dynamic>>();

  Future<void> _pickCircle(String? id) async {
    if (id == null) return;
    setState(() {
      _circleId = id;
      _options = null;
      _rows = [];
      _picked.clear();
      _members.clear();
      _loading = true;
      _error = null;
    });
    try {
      final o = await widget.loadOptions(id);
      if (!mounted || _circleId != id) return;
      final def = (o['circle'] as Map?)?['default_program'] as String?;
      final list = [
        for (final s in ((o['students'] as List?) ?? const []).cast<Map<String, dynamic>>())
          (
            id: s['student_id'] as String,
            name: s['name'] as String? ?? '—',
            program: s['program'] as String? ?? '',
            next: def != null && def != (s['program'] ?? '') ? def : '',
          ),
      ]..sort((a, b) => a.name.compareTo(b.name));
      setState(() {
        _options = o;
        _rows = list;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = ApiError.from(e).message;
        });
      }
    }
  }

  void _setNext(String sid, String next) => setState(() {
        _rows = [for (final r in _rows) r.id == sid ? (id: r.id, name: r.name, program: r.program, next: next) : r];
      });

  /// رسالة أول خطأ في الإدخال، أو null (نفس ترتيب الويب).
  String? validate() {
    if (_title.text.trim().length < 2) return 'أكمل: عنوان الاختبار';
    if (_circleId == null) return 'أكمل: الحلقة';
    final built = buildProgramExamCandidates([for (final r in _rows) (id: r.id, program: r.program, next: r.next)], _picked.toList());
    if (built.error != null) return built.error;
    if (_members.isEmpty) return 'اختر عضواً واحداً على الأقل في لجنة الاختبار';
    return null;
  }

  Future<void> _submit() async {
    final err = validate();
    if (err != null) return setState(() => _error = err);
    final built = buildProgramExamCandidates([for (final r in _rows) (id: r.id, program: r.program, next: r.next)], _picked.toList());
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final exam = await widget.create((
        circleId: _circleId!,
        title: _title.text.trim(),
        candidates: built.candidates!,
        committee: _members.toList(),
        examDate: ymd(_date),
        opId: _opId,
      ));
      widget.onCreated(exam);
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(widget.today.year - 1),
      lastDate: widget.today,
    );
    if (d != null) setState(() => _date = d);
  }

  Widget _f(String label, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label, style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          child,
        ]),
      );

  @override
  Widget build(BuildContext context) {
    if (widget.offline) {
      return const AsyncBody.empty('يحتاج اتصالاً: إنشاء اختبار البرنامج يتم عبر الإنترنت');
    }
    if (widget.circles.isEmpty) return const AsyncBody.empty('لا حلقة تحفيظ لك لإنشاء اختبار فيها');
    return ListView(padding: const EdgeInsets.fromLTRB(17, 8, 17, 28), children: [
      _f('عنوان الاختبار', TextField(controller: _title, maxLength: 160, decoration: const InputDecoration(counterText: ''))),
      _f(
        'الحلقة',
        DropdownButtonFormField<String>(
          key: const ValueKey('circle'),
          initialValue: _circleId,
          isExpanded: true,
          hint: const Text('اختر الحلقة'),
          items: [for (final c in widget.circles) DropdownMenuItem(value: c['id'] as String, child: Text(c['name'] as String? ?? ''))],
          onChanged: _pickCircle,
        ),
      ),
      _f(
        'تاريخ الاختبار',
        OutlinedButton.icon(
          onPressed: _chooseDate,
          icon: const Icon(Icons.event, color: Brand.navy),
          label: Text(ymd(_date), style: const TextStyle(color: Brand.navy)),
        ),
      ),
      if (_loading) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
      if (_options != null) ...[
        _f(
          'المختبَرون وبرنامج كل منهم التالي (كلهم في برنامج واحد)',
          _rows.isEmpty
              ? const Text('لا طلاب مسجَّلون في هذه الحلقة.', style: TextStyle(color: Brand.inkMuted))
              : Column(children: [for (final r in _rows) _candidate(r)]),
        ),
        _f(
          'لجنة الاختبار (معلمو المركز)',
          Column(children: [
            for (final t in _teachers)
              CheckboxListTile(
                key: ValueKey('member-${t['user_id']}'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                activeColor: Brand.navy,
                title: Text(t['name'] as String? ?? ''),
                value: _members.contains(t['user_id']),
                onChanged: (v) => setState(() => v == true ? _members.add(t['user_id'] as String) : _members.remove(t['user_id'])),
              ),
          ]),
        ),
      ],
      if (_error != null)
        Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700))),
      PrimaryButton(label: 'إنشاء الاختبار', icon: Icons.add_circle_outline, busy: _busy, onPressed: _submit),
    ]);
  }

  Widget _candidate(({String id, String name, String program, String next}) r) {
    final options = _circlePrograms.where((p) => p != r.program).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Brand.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Brand.line)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CheckboxListTile(
          key: ValueKey('cand-${r.id}'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          activeColor: Brand.navy,
          title: Text(r.name, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
          subtitle: Text(widget.programName[r.program] ?? (r.program.isEmpty ? 'بلا برنامج' : r.program),
              style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
          value: _picked.contains(r.id),
          onChanged: (v) => setState(() => v == true ? _picked.add(r.id) : _picked.remove(r.id)),
        ),
        DropdownButtonFormField<String>(
          key: ValueKey('next-${r.id}-${r.next}'),
          initialValue: r.next.isEmpty ? null : r.next,
          isExpanded: true,
          hint: const Text('البرنامج التالي…'),
          items: [for (final p in options) DropdownMenuItem(value: p, child: Text(widget.programName[p] ?? p))],
          onChanged: (v) => _setNext(r.id, v ?? ''),
        ),
          ]),
        ),
      ),
    );
  }
}
