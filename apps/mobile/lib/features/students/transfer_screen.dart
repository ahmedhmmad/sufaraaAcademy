import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import 'student_screen.dart' show appStudentProvider;

/// «نقل الطالب» (D154، spec/64 §7؛ في التطبيق D158 م-ب): من حلقة إلى حلقة أو من دورة إلى دورة.
/// داخل المركز فوري بلا موافقة (D300)، وبين المراكز بموافقة المشرفَين.
/// الوجهات من الخادم (transfer_destinations)؛ وإن كان له طلب قائم يُعرض بدل النموذج، ولمقدّمه إلغاؤه.
const _statusLabel = {
  'pending': 'ينتظر مشرف المركز',
  'pending_target': 'ينتظر المركز المستقبِل',
  'approved': 'نُقل',
  'rejected': 'رُفض',
  'cancelled': 'ألغاه المعلم',
  'void': 'سقط',
};
const _done = {
  'approved': 'نُقل الطالب.',
  'pending': 'أُرسل الطلب إلى مشرف المركز، ويبقى الطالب في حلقته حتى يعتمده.',
  'pending_target': 'أُرسل الطلب إلى مشرف المركز المستقبِل، ويبقى الطالب في حلقته حتى يعتمده.',
};

final _sourcesProvider = FutureProvider.autoDispose.family<List<({String enrollment, String circle, List<Map<String, dynamic>> centers})>, String>((ref, id) async {
  final api = ref.watch(apiProvider);
  final s = await ref.watch(appStudentProvider(id).future);
  final out = <({String enrollment, String circle, List<Map<String, dynamic>> centers})>[];
  for (final e in (s['enrollments'] as List? ?? const []).cast<Map<String, dynamic>>()) {
    final centers = (await api.transferDestinations(e['id'] as String)).cast<Map<String, dynamic>>();
    if (centers.isNotEmpty) out.add((enrollment: e['id'] as String, circle: e['circle'] as String? ?? '—', centers: centers));
  }
  return out;
});

final _programNamesProvider = FutureProvider.autoDispose<Map<String, String>>((ref) async {
  final o = await ref.watch(apiProvider).formOptions();
  return {for (final p in (o['hifz_programs'] as List).cast<Map<String, dynamic>>()) p['code'] as String: p['name'] as String};
});

class TransferScreen extends ConsumerWidget {
  const TransferScreen({super.key, required this.studentId});
  final String studentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final student = ref.watch(appStudentProvider(studentId));
    final sources = ref.watch(_sourcesProvider(studentId));
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Brand.paper,
        surfaceTintColor: Brand.paper,
        title: Text('نقل الطالب${student.value == null ? '' : ': ${(student.value!['student'] as Map)['name']}'}',
            style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800, fontSize: 18)),
      ),
      body: student.when(
        loading: () => const AsyncBody.loading(),
        error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(appStudentProvider(studentId))),
        data: (s) {
          final open = (s['transfers'] as List? ?? const [])
              .cast<Map<String, dynamic>>()
              .where((r) => r['status'] == 'pending' || r['status'] == 'pending_target')
              .toList();
          if (open.isNotEmpty) {
            return ListView(padding: const EdgeInsets.all(17), children: [for (final r in open) _OpenRequest(r: r, studentId: studentId)]);
          }
          return sources.when(
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(_sourcesProvider(studentId))),
            data: (src) => src.isEmpty ? const AsyncBody.empty('لا وجهة متاحة لنقل هذا الطالب') : _TransferForm(studentId: studentId, sources: src),
          );
        },
      ),
    );
  }
}

class _OpenRequest extends ConsumerStatefulWidget {
  const _OpenRequest({required this.r, required this.studentId});
  final Map<String, dynamic> r;
  final String studentId;

  @override
  ConsumerState<_OpenRequest> createState() => _OpenRequestState();
}

class _OpenRequestState extends ConsumerState<_OpenRequest> {
  bool _busy = false;

  Future<void> _cancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('إلغاء طلب النقل'),
        content: const Text('يبقى الطالب في حلقته. هل تريد إلغاء الطلب؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('تراجع')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('إلغاء الطلب')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiProvider).cancelTransfer(widget.r['id'] as String);
      ref.invalidate(appStudentProvider(widget.studentId));
      if (mounted) showToast(context, 'أُلغي طلب النقل');
    } catch (e) {
      if (mounted) showToast(context, ApiError.from(e).message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.r;
    return CardBox(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(r['kind'] == 'join' ? 'طلب ضم إلى دورة' : 'طلب نقل قائم', style: const TextStyle(color: Brand.navy, fontSize: 17, fontWeight: FontWeight.w800))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: Brand.goldSoft, borderRadius: BorderRadius.circular(20)),
            child: Text(_statusLabel[r['status']] ?? '${r['status']}', style: const TextStyle(color: Brand.goldText, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 10),
        _Line('من', '${r['from']}${r['cross_center'] == true ? ' (${r['from_center']})' : ''}'),
        _Line('إلى', '${r['to']}${r['cross_center'] == true ? ' (${r['to_center']})' : ''}'),
        _Line('السبب', '${r['reason'] ?? '—'}'),
        if (r['mine'] == true) ...[
          const SizedBox(height: 12),
          OutlineBtn(label: 'إلغاء الطلب', icon: Icons.close, onPressed: _busy ? null : _cancel),
        ],
      ]),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 56, child: Text('$label :', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700))),
          Expanded(child: Text(value, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700))),
        ]),
      );
}

class _TransferForm extends ConsumerStatefulWidget {
  const _TransferForm({required this.studentId, required this.sources});
  final String studentId;
  final List<({String enrollment, String circle, List<Map<String, dynamic>> centers})> sources;

  @override
  ConsumerState<_TransferForm> createState() => _TransferFormState();
}

class _TransferFormState extends ConsumerState<_TransferForm> {
  late String _src = widget.sources.first.enrollment;
  String? _center;
  String? _to;
  String? _program;
  final _reason = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _result;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final names = ref.watch(_programNamesProvider).value ?? const {};
    final source = widget.sources.firstWhere((s) => s.enrollment == _src, orElse: () => widget.sources.first);
    final center = source.centers.where((c) => c['center_id'] == _center).firstOrNull ?? source.centers.first;
    final circles = (center['circles'] as List? ?? const []).cast<Map<String, dynamic>>();
    final target = circles.where((c) => c['id'] == _to).firstOrNull;
    final progs = target?['type'] == 'hifz' ? ((target!['programs'] as List?) ?? const []).map((e) => '$e').where(names.containsKey).toList() : <String>[];
    final chosen = progs.isEmpty ? null : (_program != null && progs.contains(_program) ? _program : (progs.contains('hifz') ? 'hifz' : progs.first));
    final cross = center['center_id'] != source.centers.first['center_id'];

    if (_result != null) {
      return ListView(padding: const EdgeInsets.all(17), children: [
        CardBox(color: Brand.goldSoft, child: Text(_result!, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700, fontSize: 16))),
        const SizedBox(height: 14),
        PrimaryButton(label: 'العودة إلى ملف الطالب', icon: Icons.arrow_forward, onPressed: () => context.pop()),
      ]);
    }

    Widget label(String t) => Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 6),
          child: Text('$t :', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
        );
    DropdownButtonFormField<String> drop(String? v, Map<String, String> items, ValueChanged<String?> on) => DropdownButtonFormField<String>(
          key: ValueKey('$v-${items.length}-${items.keys.firstOrNull}'),
          initialValue: items.containsKey(v) ? v : null,
          isExpanded: true,
          hint: const Text('اختر'),
          items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
          onChanged: on,
        );

    return ListView(padding: const EdgeInsets.fromLTRB(17, 4, 17, 28), children: [
      label('من'),
      widget.sources.length > 1
          ? drop(_src, {for (final s in widget.sources) s.enrollment: s.circle}, (v) => setState(() {
                _src = v ?? _src;
                _center = null;
                _to = null;
                _program = null;
              }))
          : Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Brand.paper, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.line)),
              child: Text(source.circle, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
            ),
      label('إلى مركز'),
      drop(center['center_id'] as String, {
        for (var i = 0; i < source.centers.length; i++)
          source.centers[i]['center_id'] as String: '${source.centers[i]['center']}${i == 0 ? ' (مركزه الحالي)' : ''}',
      }, (v) => setState(() {
        _center = v;
        _to = null;
        _program = null;
      })),
      label('إلى'),
      drop(_to, {for (final c in circles) c['id'] as String: '${c['type'] == 'course' ? 'دورة: ' : 'تحفيظ: '}${c['name']}'}, (v) => setState(() {
        _to = v;
        _program = null;
      })),
      if (progs.length > 1) ...[
        label('البرنامج في الحلقة الجديدة'),
        drop(chosen, {for (final p in progs) p: names[p] ?? p}, (v) => setState(() => _program = v)),
      ],
      label(cross ? 'سبب النقل' : 'سبب النقل (اختياري)'),
      TextField(controller: _reason, maxLines: 2, onChanged: (_) => setState(() {})),
      const SizedBox(height: 10),
      Text(
        cross
            ? 'نقل إلى مركز آخر: يعتمده مشرف مركز الطالب ثم مشرف المركز المستقبِل، ثم يُنقل بسجله كاملاً.'
            : 'ينتقل الطالب فوراً بسجله كاملاً بلا موافقة، ويُشعَر المشرف ومعلم الحلقة الأخرى. ولا تتأثر تسجيلاته الأخرى.',
        style: const TextStyle(color: Brand.inkMuted, fontSize: 13),
      ),
      if (_error != null) ...[
        const SizedBox(height: 10),
        Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700)),
      ],
      const SizedBox(height: 16),
      PrimaryButton(
        label: cross ? 'إرسال طلب النقل' : 'نقل الطالب الآن',
        icon: Icons.swap_horiz,
        busy: _busy,
        onPressed: _to == null || (cross && _reason.text.trim().length < 3)
            ? null
            : () async {
                setState(() {
                  _busy = true;
                  _error = null;
                });
                try {
                  final r = await ref.read(apiProvider).requestTransfer(_src, _to!, chosen, _reason.text.trim());
                  ref.invalidate(appStudentProvider(widget.studentId));
                  ref.invalidate(appStudentsProvider);
                  setState(() => _result = _done[r['status']] ?? 'أُرسل الطلب.');
                } catch (e) {
                  setState(() => _error = ApiError.from(e).message);
                } finally {
                  if (mounted) setState(() => _busy = false);
                }
              },
      ),
    ]);
  }
}
