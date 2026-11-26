import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/open_circle.dart';
import '../../core/providers.dart';
import '../../data/api.dart' show TeacherApi;
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import '../reports/leaderboard_screen.dart' show hifzProgramsProvider;
import '../students/student_form_screen.dart' show formOptionsProvider;

/// مراكز المعلم التي يفتتح فيها حلقة تحفيظ (D186)؛ فارغة = لا صلاحية، فتُخفى أزرار الافتتاح.
final openCircleOptionsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  try {
    return await ref.watch(apiProvider).openCircleOptions();
  } catch (_) {
    return const []; // بلا اتصال: لا زر
  }
});

/// «افتتاح حلقة تحفيظ» (D186، spec/79) كصفحة الويب /circles/open: الحقول كاملة كالمشرف، ويصير المعلم معلمها الرئيسي. يحتاج اتصالاً.
class OpenCircleScreen extends ConsumerWidget {
  const OpenCircleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final opts = ref.watch(openCircleOptionsProvider);
    final programs = ref.watch(hifzProgramsProvider);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Brand.paper,
        surfaceTintColor: Brand.paper,
        title: const Text('افتتاح حلقة تحفيظ', style: TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
      ),
      body: opts.when(
        loading: () => const AsyncBody.loading(),
        error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(openCircleOptionsProvider)),
        data: (centers) {
          if (centers.isEmpty) return const AsyncBody.empty('افتتاح الحلقات غير متاح لك، أو لا اتصال بالإنترنت.');
          return programs.when(
            loading: () => const AsyncBody.loading(),
            error: (e, _) => AsyncBody.error(e, onRetry: () => ref.invalidate(hifzProgramsProvider)),
            data: (p) => OpenCircleForm(centers: centers, hifzPrograms: p.where((x) => x['active'] != false).toList()),
          );
        },
      ),
    );
  }
}

class OpenCircleForm extends ConsumerStatefulWidget {
  const OpenCircleForm({super.key, required this.centers, required this.hifzPrograms});
  final List<Map<String, dynamic>> centers;
  final List<Map<String, dynamic>> hifzPrograms;

  @override
  ConsumerState<OpenCircleForm> createState() => _OpenCircleFormState();
}

class _OpenCircleFormState extends ConsumerState<OpenCircleForm> {
  final _opId = TeacherApi.newOpId();
  late String? _center = widget.centers.length == 1 ? widget.centers.first['id'] as String : null;
  String? _program;
  final _name = TextEditingController();
  final _level = TextEditingController();
  final _capacity = TextEditingController();
  final _location = TextEditingController();
  final _link = TextEditingController();
  String _gender = 'mixed';
  String _delivery = 'in_person';
  final Set<String> _programs = {'hifz'};
  final Set<int> _days = {};
  bool _busy = false;
  String? _error;

  List<Map<String, dynamic>> get _catalog =>
      ((widget.centers.where((c) => c['id'] == _center).firstOrNull?['programs'] as List?) ?? const []).cast<Map<String, dynamic>>();

  @override
  void dispose() {
    for (final c in [_name, _level, _capacity, _location, _link]) {
      c.dispose();
    }
    super.dispose();
  }

  void _pickProgram(String? id) {
    setState(() {
      _program = id;
      final g = _catalog.where((p) => p['id'] == id).firstOrNull;
      if (g == null) return;
      // خصائص البرنامج تُقترح وتبقى قابلة للتعديل
      if (_name.text.trim().isEmpty) _name.text = g['name'] as String? ?? '';
      if (g['gender'] is String) _gender = g['gender'] as String;
      if (g['capacity'] != null && _capacity.text.isEmpty) _capacity.text = '${g['capacity']}';
      if (deliveryModes.containsKey(g['delivery_mode'])) _delivery = g['delivery_mode'] as String;
    });
  }

  Future<void> _submit() async {
    final r = openCircleArgs(
      center: _center,
      program: _program,
      name: _name.text,
      gender: _gender,
      level: _level.text,
      capacity: _capacity.text,
      programs: _programs,
      weekdays: _days,
      deliveryMode: _delivery,
      location: _location.text,
      meetingLink: _delivery == 'in_person' ? '' : _link.text,
      opId: _opId,
    );
    if (r.args == null) return setState(() => _error = 'أكمل أو صحّح: ${r.fields.join('، ')}');
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final made = await ref.read(apiProvider).openCircle(r.args!);
      ref.invalidate(appStudentsProvider);
      ref.invalidate(appHomeProvider);
      ref.invalidate(teacherDayProvider);
      ref.invalidate(formOptionsProvider);
      if (!mounted) return;
      showToast(context, 'افتُتحت حلقة «${made['name'] ?? ''}»، أضف طلابها');
      context.pushReplacement('/student/new');
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _f(String label, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label, style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          child,
        ]),
      );

  Widget _drop<T>(T value, Map<T, String> items, ValueChanged<T?> onChanged) => DropdownButtonFormField<T>(
        key: ValueKey('$value-${items.length}'),
        initialValue: value,
        isExpanded: true,
        items: [for (final e in items.entries) DropdownMenuItem<T>(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
        onChanged: onChanged,
      );

  Widget _chip(String label, bool on, ValueChanged<bool> set) => FilterChip(
        label: Text(label),
        selected: on,
        onSelected: set,
        selectedColor: Brand.navy,
        labelStyle: TextStyle(color: on ? Brand.white : Brand.navy, fontWeight: FontWeight.w700),
        checkmarkColor: Brand.white,
        side: BorderSide(color: on ? Brand.navy : Brand.line),
        backgroundColor: Brand.white,
      );

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.fromLTRB(17, 8, 17, 28), children: [
      if (widget.centers.length > 1)
        _f('المركز', _drop<String?>(_center, {for (final c in widget.centers) c['id'] as String: c['name'] as String}, (v) => setState(() {
              _center = v;
              _program = null;
            })))
      else
        _f('المركز', Text(widget.centers.first['name'] as String? ?? '', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700, fontSize: 16))),
      if (_catalog.isNotEmpty)
        _f('البرنامج (اختياري)', _drop<String?>(_program, {null: 'بلا برنامج', for (final p in _catalog) p['id'] as String: p['name'] as String}, _pickProgram)),
      _f('اسم الحلقة', TextField(controller: _name, maxLength: 120, decoration: const InputDecoration(counterText: '', hintText: 'فريد داخل المركز'))),
      _f('الجنس', _drop<String>(_gender, const {'mixed': 'مختلطة', 'm': 'ذكور', 'f': 'إناث'}, (v) => setState(() => _gender = v ?? 'mixed'))),
      _f('المستوى', TextField(controller: _level, maxLength: 60, decoration: const InputDecoration(counterText: ''))),
      _f('السعة القصوى', TextField(
          controller: _capacity,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(hintText: 'اتركها فارغة لسعة مفتوحة'))),
      _f('برامج الحلقة', Wrap(spacing: 8, runSpacing: 8, children: [
        for (final p in widget.hifzPrograms)
          _chip(p['name'] as String? ?? '', _programs.contains(p['code']), (v) => setState(() => v ? _programs.add(p['code'] as String) : _programs.remove(p['code']))),
      ])),
      _f('أيام انعقاد الحلقة (${_days.length})', Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (iso, label) in weekdaysOrdered) _chip(label, _days.contains(iso), (v) => setState(() => v ? _days.add(iso) : _days.remove(iso))),
      ])),
      _f('طريقة الانعقاد', _drop<String>(_delivery, deliveryModes, (v) => setState(() => _delivery = v ?? 'in_person'))),
      _f('المكان', TextField(controller: _location, maxLength: 300, decoration: const InputDecoration(counterText: ''))),
      if (_delivery != 'in_person')
        _f('رابط اللقاء', TextField(controller: _link, textDirection: TextDirection.ltr, keyboardType: TextInputType.url, decoration: const InputDecoration(hintText: 'https://'))),
      if (_error != null)
        Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700))),
      PrimaryButton(label: 'افتتاح الحلقة', icon: Icons.add_circle_outline, busy: _busy, onPressed: _submit),
    ]);
  }
}
