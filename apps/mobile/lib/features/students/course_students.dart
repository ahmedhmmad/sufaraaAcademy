import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import 'hifz_students.dart';

/// D296: معلم الدورة يختار طلابها من أسماء طلاب مركزه (الاسم وحده)، ويبقى كل طالب في حلقته.
class CourseStudentPicker extends ConsumerStatefulWidget {
  const CourseStudentPicker({super.key, required this.circleId, required this.circleName});
  final String circleId;
  final String circleName;

  @override
  ConsumerState<CourseStudentPicker> createState() => _CourseStudentPickerState();
}

class _CourseStudentPickerState extends ConsumerState<CourseStudentPicker> {
  final _q = TextEditingController();
  Timer? _timer;
  int _request = 0;
  List<Map<String, dynamic>>? _items;
  bool _more = false;
  final Map<String, String> _picked = {};
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final n = ++_request;
    try {
      final r = await ref.read(apiProvider).courseCenterStudents(widget.circleId, _q.text);
      if (!mounted || n != _request) return; // سبقه بحث أحدث
      setState(() {
        _items = ((r['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _more = r['more'] == true;
        _error = null;
      });
    } catch (e) {
      if (mounted && n == _request) setState(() => _error = ApiError.from(e).message);
    }
  }

  Future<void> _enroll() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiProvider).enrollCourseStudents(widget.circleId, _picked.keys.toList());
      final n = _picked.length;
      _picked.clear();
      ref.invalidate(appStudentsProvider);
      unawaited(ref.read(syncProvider.notifier).syncNow(force: true));
      if (mounted) showToast(context, 'سُجِّل $n في «${widget.circleName}»');
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('طلاب المركز', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      TextField(
        key: const ValueKey('picker-search'),
        controller: _q,
        decoration: const InputDecoration(hintText: 'ابحث بأي جزء من الاسم', prefixIcon: Icon(Icons.search)),
        onChanged: (_) {
          _timer?.cancel();
          _timer = Timer(const Duration(milliseconds: 350), _load);
        },
      ),
      const SizedBox(height: 8),
      if (items == null && _error == null)
        const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
      else if (items != null && items.isEmpty)
        Text(_q.text.trim().isEmpty ? 'كل طلاب المركز مسجَّلون في الدورة.' : 'لا طالب بهذا الاسم في مركزك خارج الدورة.', style: const TextStyle(color: Brand.inkMuted))
      else if (items != null)
        Container(
          height: 300,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: Brand.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.line)),
          child: Material(
            type: MaterialType.transparency,
            child: ListView.builder(
              itemCount: items.length,
              itemBuilder: (_, i) {
                final id = items[i]['id'] as String;
                final name = items[i]['full_name'] as String? ?? '';
                return CheckboxListTile(
                  key: ValueKey('pick-$id'),
                  dense: true,
                  activeColor: Brand.navy,
                  title: Text(name, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
                  value: _picked.containsKey(id),
                  onChanged: (v) => setState(() => v == true ? _picked[id] = name : _picked.remove(id)),
                );
              },
            ),
          ),
        ),
      if (_more)
        const Padding(padding: EdgeInsets.only(top: 6), child: Text('تظهر أول 50 نتيجة. اكتب جزءاً من الاسم لتضييقها.', style: TextStyle(color: Brand.inkMuted, fontSize: 12))),
      if (_picked.isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 8), child: Text('المختارون: ${_picked.values.join('، ')}', style: const TextStyle(color: Brand.navy))),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700))),
      const SizedBox(height: 10),
      PrimaryButton(
        label: _picked.isEmpty ? 'تسجيل المختارين' : 'تسجيل المختارين (${_picked.length})',
        icon: Icons.group_add_outlined,
        busy: _busy,
        onPressed: _picked.isEmpty ? null : _enroll,
      ),
    ]);
  }
}

/// طلب طالب من مركز آخر: إلى دورة ضمٌّ ويبقى في مركزه وحلقته (D296)، وإلى حلقة تحفيظ نقلٌ إلى المركز (D300).
class JoinRequestCard extends ConsumerStatefulWidget {
  const JoinRequestCard({super.key, required this.circle, required this.student, this.hifzPrograms = const []});
  final Map<String, dynamic> circle;
  final Map<String, dynamic> student;
  final List<Map<String, dynamic>> hifzPrograms;

  @override
  ConsumerState<JoinRequestCard> createState() => _JoinRequestCardState();
}

class _JoinRequestCardState extends ConsumerState<JoinRequestCard> {
  final _reason = TextEditingController();
  late final _offered = offeredPrograms(widget.circle, widget.hifzPrograms);
  late String? _program = _offered.firstOrNull?['code'] as String?;
  bool get _course => widget.circle['type'] == 'course';
  String get _what => _course ? 'الضم' : 'النقل';
  bool _busy = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_reason.text.trim().length < 3) return setState(() => _error = 'اكتب سبب $_what');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(apiProvider);
      final circle = widget.circle['id'] as String;
      final student = widget.student['id'] as String;
      if (_course) {
        await api.requestCourseJoin(circle, student, _reason.text.trim());
      } else {
        await api.requestHifzTransferIn(circle, student, _program, _reason.text.trim());
      }
      ref.invalidate(joinRequestsProvider);
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => CardBox(
        color: Brand.goldSoft,
        stripe: Brand.gold,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.student['full_name'] as String? ?? '', style: const TextStyle(color: Brand.navy, fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('طالب في ${widget.student['center']}. يوافق مشرف مركزه ثم مشرف مركزك، ${_course ? 'فينضم إلى الدورة ويبقى في حلقته ومركزه.' : 'فينتقل إلى مركزك وحلقتك بسجله كاملاً، وتبقى دوراته كما هي.'}'),
          const SizedBox(height: 12),
          if (_sent)
            Text('أُرسل طلب $_what', style: TextStyle(color: StatusColors.ok.fg, fontWeight: FontWeight.w700))
          else ...[
            ProgramField(offered: _offered, value: _program, onChanged: (v) => setState(() => _program = v)),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('join-reason'),
              controller: _reason,
              maxLength: 500,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(counterText: '', labelText: 'سبب $_what (يراه المشرفان)'),
            ),
            const SizedBox(height: 12),
            PrimaryButton(label: '${_course ? 'طلب ضمه' : 'طلب نقله'} إلى «${widget.circle['name']}»', icon: Icons.send, busy: _busy, onPressed: _send),
          ],
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700))),
        ]),
      );
}

/// طلبات طلاب المراكز الأخرى التي أرسلتُها (ضم إلى دورة أو نقل إلى حلقة)؛ فارغة بلا اتصال.
final joinRequestsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  try {
    return (await ref.watch(apiProvider).myTransferRequests()).where((r) => r['mine'] == true && r['cross_center'] == true).toList();
  } catch (_) {
    return const [];
  }
});

const _joinStatus = {
  'pending': 'بانتظار موافقة مركزه',
  'pending_target': 'بانتظار موافقة مركزك',
  'approved': 'انضم إلى الدورة',
  'rejected': 'مرفوض',
  'cancelled': 'ملغى',
  'void': 'لم يعد قائماً',
};

class JoinRequestsList extends ConsumerWidget {
  const JoinRequestsList({super.key, required this.circle});
  final Map<String, dynamic> circle;

  Future<void> _cancel(BuildContext context, WidgetRef ref, String id) async {
    try {
      await ref.read(apiProvider).cancelTransfer(id);
      if (context.mounted) showToast(context, 'أُلغي الطلب');
    } catch (e) {
      if (context.mounted) showToast(context, ApiError.from(e).message, error: true);
    }
    ref.invalidate(joinRequestsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final course = circle['type'] == 'course';
    // لا تختلط طلبات الدورات بطلبات الحلقات
    final rows = (ref.watch(joinRequestsProvider).value ?? const []).where((r) => (r['kind'] == 'join') == course).toList();
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(course ? 'طلبات الضم التي أرسلتها' : 'طلبات النقل التي أرسلتها', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      for (final r in rows.take(20))
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: CardBox(
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${r['student']}', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800)),
                  Text('${r['to']} · ${r['status'] == 'approved' && !course ? 'انتقل إلى الحلقة' : _joinStatus[r['status']] ?? r['status']}', style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
                  if (r['status'] == 'rejected' && r['note'] != null) Text('السبب: ${r['note']}', style: TextStyle(color: StatusColors.bad.fg, fontSize: 13)),
                ]),
              ),
              if (r['status'] == 'pending' || r['status'] == 'pending_target') TextButton(onPressed: () => _cancel(context, ref, r['id'] as String), child: const Text('إلغاء')),
            ]),
          ),
        ),
    ]);
  }
}
