import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/providers.dart';
import '../../core/sync.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';
import 'course_students.dart';

/// D186 (spec/79): إضافة طالب موجود في مركز المعلم بلا تسجيل نشط (منسحب، أو مستورد بلا حلقة) إلى حلقته،
/// بمطابقة تامة لرقم الهوية عبر خادم التطبيق. ومن في حلقة أخرى يُنقل بطلب نقل (D154). كـ ExistingStudentEnroll في الويب.
const _reasons = {
  'in_other_circle': 'الطالب مسجَّل في حلقة أخرى: يُنقل بطلب نقل من مشرف المركز.',
  'already_in_circle': 'الطالب مسجَّل في هذه الحلقة.',
  'join_request_pending': 'طلب ضمه إلى هذه الدورة قائم، بانتظار الموافقة.',
  'student_inactive': 'حساب الطالب موقوف: راجع مشرف المركز.',
};

class ExistingStudentEnroll extends ConsumerStatefulWidget {
  const ExistingStudentEnroll({super.key, required this.circles, required this.hifzPrograms});
  final List<Map<String, dynamic>> circles;
  final List<Map<String, dynamic>> hifzPrograms;

  @override
  ConsumerState<ExistingStudentEnroll> createState() => _ExistingStudentEnrollState();
}

class _ExistingStudentEnrollState extends ConsumerState<ExistingStudentEnroll> {
  late String? _circleId = widget.circles.isEmpty ? null : widget.circles.first['id'] as String;
  final _nid = TextEditingController();
  Map<String, dynamic>? _result;
  String? _program;
  bool _busy = false;
  String? _error;

  Map<String, dynamic>? get _circle => widget.circles.where((c) => c['id'] == _circleId).firstOrNull;
  List<Map<String, dynamic>> get _offered {
    final c = _circle;
    if (c == null || c['type'] != 'hifz') return const [];
    final codes = ((c['programs'] as List?) ?? const []).map((e) => '$e').toSet();
    return widget.hifzPrograms.where((p) => codes.contains(p['code'])).toList();
  }

  @override
  void dispose() {
    _nid.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    final id = _circleId;
    if (id == null || _nid.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
      _result = null;
    });
    try {
      final r = await ref.read(apiProvider).findStudent(id, _nid.text.trim());
      setState(() {
        _result = r;
        _program = _offered.isEmpty ? null : _offered.first['code'] as String;
      });
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _enroll() async {
    final st = (_result?['student'] as Map?)?.cast<String, dynamic>();
    if (st == null || _circleId == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiProvider).enrollStudent(st['id'] as String, _circleId!, _program);
      ref.invalidate(appStudentsProvider);
      if (!mounted) return;
      final course = _circle?['type'] == 'course';
      showToast(context, 'سُجِّل ${st['full_name'] ?? 'الطالب'} في ${course ? 'الدورة' : 'الحلقة'}');
      if (course) {
        // في الدورة يبقى المعلم في الشاشة ليضيف غيره
        _nid.clear();
        setState(() => _result = null);
        unawaited(ref.read(syncProvider.notifier).syncNow(force: true));
        return;
      }
      context.pushReplacement('/student/${st['id']}');
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t, style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w700)),
      );

  @override
  Widget build(BuildContext context) {
    final st = (_result?['student'] as Map?)?.cast<String, dynamic>();
    // D296: في الدورة، طالب المركز الآخر يُطلب ضمه ولا يُسجَّل مباشرة
    final other = _result?['reason'] == 'other_center' ? st : null;
    final notFound = _result != null && _result!['found'] != true && other == null;
    final course = _circle?['type'] == 'course';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.circles.length > 1) ...[
        _label('الحلقة'),
        DropdownButtonFormField<String>(
          initialValue: _circleId,
          isExpanded: true,
          items: [for (final c in widget.circles) DropdownMenuItem(value: c['id'] as String, child: Text(c['name'] as String? ?? ''))],
          onChanged: (v) => setState(() {
            _circleId = v;
            _result = null;
          }),
        ),
        const SizedBox(height: 14),
      ],
      if (course) ...[
        const Text('اكتب رقم هوية الطالب، ثم أرسل طلب ضمه. ينضم بعد موافقة مشرف مركزه ثم مشرف مركزك، ويبقى في مركزه وحلقته.', style: TextStyle(color: Brand.inkMuted)),
        const SizedBox(height: 12),
      ],
      _label('رقم هوية الطالب'),
      TextField(
        controller: _nid,
        textDirection: TextDirection.ltr,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(hintText: course ? 'مطابقة تامة، في كل المراكز' : 'مطابقة تامة، في طلاب مركزك'),
        onSubmitted: (_) => _find(),
      ),
      const SizedBox(height: 12),
      OutlineBtn(label: 'بحث', icon: Icons.search, onPressed: _busy ? null : _find),
      const SizedBox(height: 16),
      if (notFound)
        Text(_reasons[_result!['reason']] ?? 'لا طالب بهذا الرقم في مركزك. أضفه طالباً جديداً.',
            style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700)),
      if (other != null) JoinRequestCard(key: ValueKey('join-${other['id']}'), circleId: _circleId!, circleName: _circle?['name'] as String? ?? '', student: other),
      if (st != null && other == null)
        CardBox(
          color: Brand.goldSoft,
          stripe: Brand.gold,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(st['full_name'] as String? ?? '', style: const TextStyle(color: Brand.navy, fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              st['last_circle'] == null
                  ? 'لم يُسجَّل في حلقة من قبل'
                  : 'آخر حلقة: ${st['last_circle']}${st['ended_on'] == null ? '' : '، انتهى تسجيله في ${st['ended_on']}'}',
              style: const TextStyle(color: Brand.inkMuted),
            ),
            if (_offered.isNotEmpty) ...[
              const SizedBox(height: 12),
              _label('البرنامج'),
              DropdownButtonFormField<String>(
                initialValue: _program,
                isExpanded: true,
                items: [for (final p in _offered) DropdownMenuItem(value: p['code'] as String, child: Text(p['name'] as String? ?? ''))],
                onChanged: (v) => setState(() => _program = v),
              ),
            ],
            const SizedBox(height: 14),
            PrimaryButton(label: 'تسجيل في «${_circle?['name'] ?? ''}»', icon: Icons.person_add_alt_1, busy: _busy, onPressed: _enroll),
          ]),
        ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(_error!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700)),
        ),
      if (course) ...[const SizedBox(height: 22), const JoinRequestsList()],
    ]);
  }
}
