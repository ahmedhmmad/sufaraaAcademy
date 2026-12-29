import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import 'course_students.dart';
import 'hifz_students.dart';

/// «مركز آخر» (D296، D300): بمطابقة تامة لرقم الهوية عبر خادم التطبيق. كـ ExistingStudentEnroll في الويب.
/// الدورة: طلب ضم ويبقى في مركزه وحلقته. حلقة التحفيظ: طلب نقل إلى المركز. وكلاهما بموافقة المشرفَين.
class ExistingStudentEnroll extends ConsumerStatefulWidget {
  const ExistingStudentEnroll({super.key, required this.circle, required this.hifzPrograms});
  final Map<String, dynamic> circle;
  final List<Map<String, dynamic>> hifzPrograms;

  @override
  ConsumerState<ExistingStudentEnroll> createState() => _ExistingStudentEnrollState();
}

class _ExistingStudentEnrollState extends ConsumerState<ExistingStudentEnroll> {
  final _nid = TextEditingController();
  Map<String, dynamic>? _result;
  bool _busy = false;
  String? _error;

  String get _circleId => widget.circle['id'] as String;
  bool get _course => widget.circle['type'] == 'course';

  @override
  void dispose() {
    _nid.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    if (_nid.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
      _result = null;
    });
    try {
      final r = await ref.read(apiProvider).findStudent(_circleId, _nid.text.trim());
      if (mounted) setState(() => _result = r);
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _reset() {
    _nid.clear();
    setState(() => _result = null);
  }

  /// طالب من مركز الدورة نفسه: يُسجَّل مباشرة ويبقى في حلقته
  Future<void> _enrollInCourse(Map<String, dynamic> st) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiProvider).enrollStudent(st['id'] as String, _circleId, null);
      ref.invalidate(appStudentsProvider);
      unawaited(ref.read(syncProvider.notifier).syncNow(force: true));
      if (!mounted) return;
      showToast(context, 'سُجِّل ${st['full_name'] ?? 'الطالب'} في الدورة');
      _reset();
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final found = r?['found'] == true ? (r!['student'] as Map).cast<String, dynamic>() : null;
    final other = r == null || found != null ? null : ((r['student'] ?? r['transfer']) as Map?)?.cast<String, dynamic>();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
        _course
            ? 'اكتب رقم هوية الطالب، ثم أرسل طلب ضمه. ينضم بعد موافقة مشرف مركزه ثم مشرف مركزك، ويبقى في مركزه وحلقته.'
            : 'اكتب رقم هوية الطالب، ثم أرسل طلب نقله. ينتقل إلى مركزك وحلقتك بعد موافقة مشرف مركزه ثم مشرف مركزك.',
        style: const TextStyle(color: Brand.inkMuted),
      ),
      const SizedBox(height: 12),
      const Text('رقم هوية الطالب', style: TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      TextField(
        controller: _nid,
        textDirection: TextDirection.ltr,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(hintText: 'مطابقة تامة، في كل المراكز'),
        onSubmitted: (_) => _find(),
      ),
      const SizedBox(height: 12),
      OutlineBtn(label: 'بحث', icon: Icons.search, onPressed: _busy ? null : _find),
      const SizedBox(height: 16),
      if (other != null)
        JoinRequestCard(key: ValueKey('join-${other['id']}'), circle: widget.circle, student: other, hifzPrograms: widget.hifzPrograms)
      else if (r != null && found == null)
        Text(findStudentReasons[r['reason']] ?? 'لا طالب بهذا الرقم. أضفه طالباً جديداً.', style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700)),
      if (found != null)
        _course
            ? CardBox(
                color: Brand.goldSoft,
                stripe: Brand.gold,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(found['full_name'] as String? ?? '', style: const TextStyle(color: Brand.navy, fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 14),
                  PrimaryButton(label: 'تسجيله في «${widget.circle['name'] ?? ''}»', icon: Icons.person_add_alt_1, busy: _busy, onPressed: () => _enrollInCourse(found)),
                ]),
              )
            : HifzEnrollCard(key: ValueKey('enroll-${found['id']}'), circle: widget.circle, student: found, hifzPrograms: widget.hifzPrograms, onDone: _reset),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700)),
        ),
      const SizedBox(height: 22),
      JoinRequestsList(circle: widget.circle),
    ]);
  }
}
