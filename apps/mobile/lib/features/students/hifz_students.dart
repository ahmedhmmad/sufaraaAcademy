import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

/// برامج حلقة التحفيظ من برامج الأكاديمية؛ فارغة للدورة.
List<Map<String, dynamic>> offeredPrograms(Map<String, dynamic> circle, List<Map<String, dynamic>> all) {
  if (circle['type'] != 'hifz') return const [];
  final codes = ((circle['programs'] as List?) ?? const []).map((e) => '$e').toSet();
  return all.where((p) => codes.contains(p['code'])).toList();
}

/// قائمة برنامج الطالب في حلقة التحفيظ؛ لا تظهر بلا برامج.
class ProgramField extends StatelessWidget {
  const ProgramField({super.key, required this.offered, required this.value, required this.onChanged});
  final List<Map<String, dynamic>> offered;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => offered.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 12),
          child: DropdownButtonFormField<String>(
            initialValue: value,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'البرنامج'),
            items: [for (final p in offered) DropdownMenuItem(value: p['code'] as String, child: Text(p['name'] as String? ?? ''))],
            onChanged: onChanged,
          ),
        );
}

/// D300 (spec/132): تأكيد تسجيل طالب من المركز في حلقة التحفيظ. من كان في حلقة أخرى بالمركز ينتقل فوراً بلا موافقة، وتبقى دوراته.
class HifzEnrollCard extends ConsumerStatefulWidget {
  const HifzEnrollCard({super.key, required this.circle, required this.student, required this.hifzPrograms, required this.onDone});
  final Map<String, dynamic> circle;

  /// {id, full_name, current_circle}
  final Map<String, dynamic> student;
  final List<Map<String, dynamic>> hifzPrograms;
  final VoidCallback onDone;

  @override
  ConsumerState<HifzEnrollCard> createState() => _HifzEnrollCardState();
}

class _HifzEnrollCardState extends ConsumerState<HifzEnrollCard> {
  late final _offered = offeredPrograms(widget.circle, widget.hifzPrograms);
  late String? _program = _offered.firstOrNull?['code'] as String?;
  bool _busy = false;
  String? _error;

  Future<void> _enroll() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final moving = widget.student['current_circle'] != null;
    try {
      await ref.read(apiProvider).enrollStudent(widget.student['id'] as String, widget.circle['id'] as String, _program);
      ref.invalidate(appStudentsProvider);
      unawaited(ref.read(syncProvider.notifier).syncNow(force: true));
      if (!mounted) return;
      showToast(context, '${moving ? 'نُقل' : 'سُجِّل'} ${widget.student['full_name']} ${moving ? 'إلى' : 'في'} «${widget.circle['name']}»');
      widget.onDone();
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.student['current_circle'];
    return CardBox(
      color: Brand.goldSoft,
      stripe: Brand.gold,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(widget.student['full_name'] as String? ?? '', style: const TextStyle(color: Brand.navy, fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(now == null
            ? 'ليس في حلقة تحفيظ الآن. وإن كان في دورة فيبقى فيها.'
            : 'هو الآن في حلقة «$now». ينتقل إلى حلقتك فوراً بلا موافقة، ويبقى سجله ودوراته كما هي.'),
        ProgramField(offered: _offered, value: _program, onChanged: (v) => setState(() => _program = v)),
        const SizedBox(height: 14),
        PrimaryButton(
          label: now == null ? 'تسجيله في «${widget.circle['name']}»' : 'نقله إلى «${widget.circle['name']}»',
          icon: now == null ? Icons.person_add_alt_1 : Icons.swap_horiz,
          busy: _busy,
          onPressed: _enroll,
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700))),
      ]),
    );
  }
}

const findStudentReasons = {
  'already_in_circle': 'الطالب مسجَّل هنا من قبل.',
  'join_request_pending': 'أُرسل طلب ضمه من قبل، وينتظر الموافقة.',
  'transfer_request_pending': 'للطالب طلب نقل قائم ينتظر الموافقة.',
  'student_inactive': 'حساب الطالب موقوف: راجع مشرف المركز.',
};

/// D300: معلم حلقة التحفيظ يبحث في طلاب مركزه بأي جزء من الاسم أو برقم الهوية، ويرى حلقة كل طالب الحالية.
class HifzStudentPicker extends ConsumerStatefulWidget {
  const HifzStudentPicker({super.key, required this.circle, required this.hifzPrograms});
  final Map<String, dynamic> circle;
  final List<Map<String, dynamic>> hifzPrograms;

  @override
  ConsumerState<HifzStudentPicker> createState() => _HifzStudentPickerState();
}

class _HifzStudentPickerState extends ConsumerState<HifzStudentPicker> {
  static final _number = RegExp(r'^[\d٠-٩\s-]{5,}$');
  final _q = TextEditingController();
  Timer? _timer;
  int _request = 0;
  List<Map<String, dynamic>>? _items;
  String _empty = '';
  bool _more = false;
  Map<String, dynamic>? _picked;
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
    final q = _q.text.trim();
    final id = widget.circle['id'] as String;
    List<Map<String, dynamic>> items;
    var more = false;
    var empty = '';
    try {
      if (_number.hasMatch(q)) {
        final r = await ref.read(apiProvider).findStudent(id, q);
        items = [if (r['found'] == true) (r['student'] as Map).cast<String, dynamic>()];
        empty = r['reason'] == 'other_center_transfer'
            ? 'الطالب في ${(r['transfer'] as Map?)?['center'] ?? 'مركز آخر'}: اطلب نقله من «مركز آخر».'
            : findStudentReasons[r['reason']] ?? 'لا طالب بهذا الرقم في مركزك.';
      } else {
        final r = await ref.read(apiProvider).courseCenterStudents(id, q);
        items = ((r['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
        more = r['more'] == true;
        empty = q.isEmpty ? 'كل طلاب المركز في حلقتك.' : 'لا طالب بهذا الاسم في مركزك خارج حلقتك.';
      }
    } catch (e) {
      if (mounted && n == _request) setState(() => _error = ApiError.from(e).message);
      return;
    }
    if (!mounted || n != _request) return; // سبقه بحث أحدث
    setState(() {
      _items = items;
      _more = more;
      _empty = empty;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final picked = _picked;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('طلاب المركز', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      TextField(
        key: const ValueKey('picker-search'),
        controller: _q,
        decoration: const InputDecoration(hintText: 'ابحث بأي جزء من الاسم، أو برقم الهوية', prefixIcon: Icon(Icons.search)),
        onChanged: (_) {
          if (_picked != null) setState(() => _picked = null);
          _timer?.cancel();
          _timer = Timer(const Duration(milliseconds: 350), _load);
        },
      ),
      const SizedBox(height: 8),
      if (picked != null) ...[
        HifzEnrollCard(
          key: ValueKey('enroll-${picked['id']}'),
          circle: widget.circle,
          student: picked,
          hifzPrograms: widget.hifzPrograms,
          onDone: () {
            _q.clear();
            setState(() => _picked = null);
            _load();
          },
        ),
        TextButton(onPressed: () => setState(() => _picked = null), child: const Text('اختيار طالب آخر')),
      ] else if (items == null && _error == null)
        const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
      else if (items != null && items.isEmpty)
        Text(_empty, style: const TextStyle(color: Brand.inkMuted))
      else if (items != null)
        Container(
          height: 340,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: Brand.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Brand.line)),
          child: Material(
            type: MaterialType.transparency,
            child: ListView.builder(
              itemCount: items.length,
              itemBuilder: (_, i) => ListTile(
                key: ValueKey('pick-${items[i]['id']}'),
                dense: true,
                title: Text(items[i]['full_name'] as String? ?? '', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700)),
                subtitle: Text(items[i]['current_circle'] == null ? 'ليس في حلقة' : 'في حلقة: ${items[i]['current_circle']}', style: const TextStyle(color: Brand.inkMuted)),
                trailing: const Icon(Icons.add_circle_outline, color: Brand.gold),
                onTap: () => setState(() => _picked = items[i]),
              ),
            ),
          ),
        ),
      if (_more && picked == null)
        const Padding(padding: EdgeInsets.only(top: 6), child: Text('تظهر أول 50 نتيجة. اكتب جزءاً من الاسم لتضييقها.', style: TextStyle(color: Brand.inkMuted, fontSize: 12))),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700))),
    ]);
  }
}
