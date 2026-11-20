import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../data/api.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

final examSheetProvider = FutureProvider.family<Map<String, dynamic>, String>(
  (ref, id) => ref.watch(apiProvider).examSheet(id),
);

/// معاينة المجموع في الشاشة بنفس صيغة compute_exam_result في الخادم (للعرض فقط؛ المعتمد ما يحسبه الخادم).
({double total, String? grade}) previewExamTotal(
    Map<String, dynamic> snapshot, Map<String, num> scores, int mistakes, int hesitations) {
  final crit = snapshot['criteria'] as Map<String, dynamic>? ?? const {};
  var sum = 0.0;
  for (final it in (crit['items'] as List? ?? const []).cast<Map<String, dynamic>>()) {
    final max = (it['max'] as num).toDouble();
    sum += (it['weight'] as num).toDouble() * (scores[it['key']] ?? 0) / max;
  }
  final pen = crit['penalties'] as Map<String, dynamic>? ?? const {};
  sum -= mistakes * ((pen['mistake'] as num?) ?? 0) + hesitations * ((pen['hesitation'] as num?) ?? 0);
  final total = (sum.clamp(0, 100) * 100).round() / 100;
  final bands = (snapshot['grade_bands'] as List? ?? const []).cast<Map<String, dynamic>>().toList()
    ..sort((a, b) => (b['min'] as num).compareTo(a['min'] as num));
  final grade = bands.where((b) => (b['min'] as num) <= total).firstOrNull?['label'] as String?;
  return (total: total, grade: grade);
}

/// «رصد اختبار» (البرومبت 2-د): المختبَرون، ولكل منهم ورقة بالبنود والأخطاء والتنبيهات.
class ExamSheetScreen extends ConsumerWidget {
  const ExamSheetScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(examSheetProvider(id));
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'رصد اختبار', onBack: () => context.pop()),
        Expanded(
          child: data.when(
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(examSheetProvider(id))),
            data: (d) {
              final exam = d['exam'] as Map<String, dynamic>;
              final rows = ((d['rows'] as List?) ?? const []).cast<Map<String, dynamic>>();
              final scoring = exam['status'] == 'scoring';
              final scored = rows.where((r) => r['result'] != null).length;
              return RefreshIndicator(
                color: Brand.gold,
                onRefresh: () => ref.refresh(examSheetProvider(id).future),
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  CardBox(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(exam['title'] as String? ?? '', style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 6),
                      Text('رُصد $scored من ${rows.length}', style: const TextStyle(color: Brand.inkMuted)),
                      const SizedBox(height: 8),
                      GoldProgress(rows.isEmpty ? 0 : scored / rows.length),
                      if (!scoring) ...[
                        const SizedBox(height: 10),
                        Text(ErrorDictionary.instance.messageFor('invalid_state', reason: 'exam_not_scoring'),
                            style: TextStyle(color: StatusColors.bad.fg)),
                      ],
                    ]),
                  ),
                  const SizedBox(height: 14),
                  for (var i = 0; i < rows.length; i++)
                    _CandidateRow(
                      row: rows[i],
                      alt: i.isOdd,
                      onTap: scoring
                          ? () => showModalBottomSheet<void>(
                                context: context,
                                isScrollControlled: true,
                                backgroundColor: Brand.white,
                                shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
                                builder: (_) => _ScoreSheet(examId: id, exam: exam, row: rows[i]),
                              )
                          : null,
                    ),
                ]),
              );
            },
          ),
        ),
      ]),
    );
  }
}

class _CandidateRow extends StatelessWidget {
  const _CandidateRow({required this.row, required this.alt, required this.onTap});
  final Map<String, dynamic> row;
  final bool alt;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final r = row['result'] as Map<String, dynamic>?;
    final passed = r?['passed'] == true;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CardBox(
        color: alt ? Brand.navyLight : Brand.white,
        onTap: onTap,
        child: Row(children: [
          Initials(row['name'] as String? ?? '', size: 40),
          const SizedBox(width: 12),
          Expanded(child: Text(row['name'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w700))),
          if (r == null)
            const Text('لم يُرصد', style: TextStyle(color: Brand.inkMuted))
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: passed ? StatusColors.ok.bg : StatusColors.bad.bg,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text('${r['total']} · ${r['grade']}',
                  style: TextStyle(color: passed ? StatusColors.ok.fg : StatusColors.bad.fg, fontWeight: FontWeight.w700)),
            ),
          if (onTap != null) const Icon(Icons.chevron_left, color: Brand.navy),
        ]),
      ),
    );
  }
}

class _ScoreSheet extends ConsumerStatefulWidget {
  const _ScoreSheet({required this.examId, required this.exam, required this.row});
  final String examId;
  final Map<String, dynamic> exam;
  final Map<String, dynamic> row;

  @override
  ConsumerState<_ScoreSheet> createState() => _ScoreSheetState();
}

class _ScoreSheetState extends ConsumerState<_ScoreSheet> {
  late final List<Map<String, dynamic>> _items;
  final Map<String, TextEditingController> _scores = {};
  int _mistakes = 0;
  int _hesitations = 0;
  final _notes = TextEditingController();
  bool _busy = false;
  String? _error;
  final String _opId = TeacherApi.newOpId();

  Map<String, dynamic> get _snapshot => widget.exam['template_snapshot'] as Map<String, dynamic>? ?? const {};

  @override
  void initState() {
    super.initState();
    _items = ((_snapshot['criteria'] as Map?)?['items'] as List? ?? const []).cast<Map<String, dynamic>>();
    final r = widget.row['result'] as Map<String, dynamic>?;
    final prev = (r?['scores'] as Map?) ?? const {};
    for (final it in _items) {
      final v = prev[it['key']];
      _scores[it['key'] as String] = TextEditingController(text: v == null ? '' : '$v')..addListener(() => setState(() {}));
    }
    _mistakes = (r?['mistakes'] as num?)?.toInt() ?? 0;
    _hesitations = (r?['hesitations'] as num?)?.toInt() ?? 0;
    _notes.text = r?['notes'] as String? ?? '';
  }

  @override
  void dispose() {
    for (final c in _scores.values) {
      c.dispose();
    }
    _notes.dispose();
    super.dispose();
  }

  Map<String, num> get _values => {for (final e in _scores.entries) e.key: num.tryParse(e.value.text.trim()) ?? 0};

  Future<void> _save() async {
    for (final it in _items) {
      final v = num.tryParse(_scores[it['key']]!.text.trim());
      if (v == null || v < 0 || v > (it['max'] as num)) {
        setState(() => _error = 'درجة «${it['label']}» يجب أن تكون بين 0 و${it['max']}');
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = widget.row['result'] as Map<String, dynamic>?;
      await ref.read(apiProvider).submitExamScores(widget.examId, [
        {
          'student_id': widget.row['student_id'],
          'scores': _values,
          'mistakes': _mistakes,
          'hesitations': _hesitations,
          'notes': _notes.text,
          'client_op_id': _opId,
          'base_version': ?r?['version'],
        },
      ]);
      ref.invalidate(examSheetProvider(widget.examId));
      if (mounted) {
        Navigator.pop(context);
        showToast(context, 'حُفظت درجات ${widget.row['name']}');
      }
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = previewExamTotal(_snapshot, _values, _mistakes, _hesitations);
    final pen = (_snapshot['criteria'] as Map?)?['penalties'] as Map?;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.viewInsetsOf(context).bottom + 16),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.row['name'] as String? ?? '', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          for (final it in _items)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(children: [
                Expanded(
                  child: Text('${it['label']} (من ${it['max']}) :',
                      style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
                ),
                SizedBox(
                  width: 100,
                  child: TextField(
                    controller: _scores[it['key']],
                    textAlign: TextAlign.center,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  ),
                ),
              ]),
            ),
          if (pen?['mistake'] != null) _Counter(label: 'الأخطاء', value: _mistakes, onChanged: (v) => setState(() => _mistakes = v)),
          if (pen?['hesitation'] != null)
            _Counter(label: 'التنبيهات', value: _hesitations, onChanged: (v) => setState(() => _hesitations = v)),
          const SizedBox(height: 6),
          TextField(controller: _notes, maxLength: 1000, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)')),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Brand.navyLight, borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Expanded(
                child: Text('المجموع ${preview.total}${preview.grade == null ? '' : ' · ${preview.grade}'}',
                    style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700, fontSize: 17)),
              ),
              const Text('يحسبه النظام عند الحفظ', style: TextStyle(color: Brand.inkMuted, fontSize: 12)),
            ]),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: StatusColors.bad.fg)),
          ],
          const SizedBox(height: 14),
          PrimaryButton(label: 'حفظ الدرجات', busy: _busy, onPressed: _save),
        ]),
      ),
    );
  }
}

class _Counter extends StatelessWidget {
  const _Counter({required this.label, required this.value, required this.onChanged});
  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          Expanded(child: Text('$label :', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700))),
          IconButton.outlined(onPressed: value > 0 ? () => onChanged(value - 1) : null, icon: const Icon(Icons.remove)),
          SizedBox(
            width: 44,
            child: Text('$value', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ),
          IconButton.outlined(onPressed: () => onChanged(value + 1), icon: const Icon(Icons.add)),
        ]),
      );
}
