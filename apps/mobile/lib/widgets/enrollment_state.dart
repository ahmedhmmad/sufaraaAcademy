import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/errors.dart';
import '../core/offline_actions.dart';
import '../core/providers.dart';
import '../core/sync.dart';
import '../theme/brand.dart';
import 'common.dart';

/// D243 / spec/100: حالة تسجيل الطالب في الحلقة (مسجّل، متوقف بإجازة أو متقطّع، منقطع)، منفصلة عن حضور اليوم.
const enrollmentStateLabels = {
  'regular': 'مسجّل',
  'paused/temporary': 'متوقف (إجازة)',
  'paused/intermittent': 'متوقف (متقطّع)',
  'lapsed': 'منقطع',
};

String enrollmentStateKey(Map<String, dynamic> s) {
  final st = s['attendance_state'] as String? ?? 'regular';
  return st == 'paused' ? 'paused/${s['pause_reason'] ?? 'intermittent'}' : st;
}

bool isRegularEnrollment(Map<String, dynamic> s) => (s['attendance_state'] as String? ?? 'regular') == 'regular';

/// D244 بتعديل المالك 2026-12-08: كل متوقف (إجازةً أو متقطّعاً) والمنقطع لا يُسجَّل لهم حضور ولا غياب ولا رصد (والخادم يتخطاهم)
bool isAttendanceBlocked(Map<String, dynamic> s) => s['attendance_state'] == 'lapsed' || s['attendance_state'] == 'paused';

/// قرار المالك 2026-12-08 (تعديل D244): المتوقف متقطّعاً يُعاد «مسجّلاً» بتأكيد عند الضغط على «حاضر»
bool isIntermittent(Map<String, dynamic> s) =>
    s['attendance_state'] == 'paused' && (s['pause_reason'] ?? 'intermittent') == 'intermittent';

/// يسأل «إعادته إلى مسجّل؟»، وعند التأكيد يضع تغيير الحالة في الطابور (قبل عملية الحضور، فيحفظ FIFO الترتيب)
Future<bool> confirmReturnToRegular(BuildContext context, WidgetRef ref, String circleId, Map<String, dynamic> student) async {
  final enrollmentId = student['enrollment_id'] as String?;
  if (enrollmentId == null) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('إعادته إلى «مسجّل»؟'),
      content: Text('${student['name'] ?? 'الطالب'} متوقف (متقطّع). يُعاد «مسجّلاً» ثم يُسجَّل حضوره.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('نعم، أعده مسجّلاً')),
      ],
    ),
  );
  if (ok != true) return false;
  try {
    await ref.read(offlineActionsProvider).setEnrollmentState(
        circleId: circleId, enrollmentId: enrollmentId, state: 'regular', reason: 'عاد إلى الحضور');
    return true;
  } catch (_) {
    if (context.mounted) showToast(context, 'تعذّر الحفظ', error: true);
    return false;
  }
}

/// تنبيه المتوقف والمنقطع في الرصد الأسبوعي (تعديل D244، مراجعة 2)
class BlockedHint extends StatelessWidget {
  const BlockedHint({super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text('غيّر الحالة إلى «مسجّل» لتسجيل حضوره ورصده',
            style: TextStyle(color: Brand.goldText, fontSize: 12, fontWeight: FontWeight.w700)),
      );
}

/// ترتيب الكشف: المسجّلون ثم المتوقفون ثم المنقطعون (والترتيب داخلهم كما هو)
int enrollmentStateOrder(Map<String, dynamic> s) => switch (s['attendance_state']) { 'paused' => 1, 'lapsed' => 2, _ => 0 };

List<Map<String, dynamic>> sortByEnrollmentState(List<Map<String, dynamic>> students) {
  final indexed = [for (var i = 0; i < students.length; i++) (i, students[i])];
  indexed.sort((a, b) {
    final c = enrollmentStateOrder(a.$2).compareTo(enrollmentStateOrder(b.$2));
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

/// شارة صغيرة: لا شيء للمسجّل، وذهبية للمتوقف، وكحلية فاتحة للمنقطع
class EnrollmentStateTag extends StatelessWidget {
  const EnrollmentStateTag(this.student, {super.key});
  final Map<String, dynamic> student;

  @override
  Widget build(BuildContext context) {
    final key = enrollmentStateKey(student);
    if (key == 'regular') return const SizedBox.shrink();
    final lapsed = key == 'lapsed';
    final until = key == 'paused/temporary' && student['expected_return'] != null ? ' حتى ${student['expected_return']}' : '';
    return Container(
      margin: const EdgeInsets.only(top: 3),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: lapsed ? Brand.navyLight : Brand.goldSoft,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: lapsed ? Brand.line : Brand.goldLight),
      ),
      child: Text('${enrollmentStateLabels[key]}$until',
          style: TextStyle(color: lapsed ? Brand.navy : Brand.goldText, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}

String _ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// «تغيير الحالة»: يُحفظ في الطابور فيعمل دون اتصال، ويُطبَّق مباشرة عند الإرسال دون موافقة.
Future<void> showEnrollmentStateSheet(BuildContext context, WidgetRef ref, {required String circleId, required Map<String, dynamic> student}) async {
  final enrollmentId = student['enrollment_id'] as String?;
  if (enrollmentId == null) {
    showToast(context, 'حدّث البيانات أولاً (مزامنة) ثم أعد المحاولة', error: true);
    return;
  }
  var choice = enrollmentStateKey(student);
  DateTime? ret;
  String? problem;
  final reason = TextEditingController();
  final now = DateTime.now();
  final first = DateTime(now.year, now.month, now.day + 1);
  final last = DateTime(now.year, now.month + 1, now.day - 1); // الإجازة أقل من شهر

  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Brand.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) {
        final temporary = choice == 'paused/temporary';
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.viewInsetsOf(ctx).bottom + 16),
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('حالة تسجيل ${student['name'] ?? ''}', style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 8),
            RadioGroup<String>(
              groupValue: choice,
              onChanged: (v) => setSheet(() => choice = v ?? choice),
              child: Column(children: [
                for (final e in enrollmentStateLabels.entries)
                  RadioListTile<String>(value: e.key, dense: true, activeColor: Brand.gold, title: Text(e.value)),
              ]),
            ),
            if (temporary)
              OutlineBtn(
                label: ret == null ? 'تاريخ العودة المتوقَّع (أقل من شهر)' : 'العودة: ${_ymd(ret!)}',
                icon: Icons.event,
                onPressed: () async {
                  final d = await showDatePicker(context: ctx, firstDate: first, lastDate: last, initialDate: ret ?? first);
                  if (d != null) setSheet(() => ret = d);
                },
              ),
            const SizedBox(height: 8),
            TextField(
              controller: reason,
              maxLength: 500,
              decoration: const InputDecoration(labelText: 'السبب (اختياري)', hintText: 'مثال: سفر مع الأسرة'),
              onChanged: (_) => setSheet(() => problem = null),
            ),
            if (problem != null) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(problem!, style: TextStyle(color: StatusColors.bad.fg, fontWeight: FontWeight.w700))),
            const Text('يُطبَّق مباشرة، ويُبلَّغ مشرف المركز ومشرف التحفيظ.', style: TextStyle(color: Brand.inkMuted, fontSize: 12)),
            const SizedBox(height: 8),
            // الزر مفعّل دائماً: ما ينقص يُذكر بوضوح بدل زر لا يستجيب
            PrimaryButton(
              label: 'حفظ',
              onPressed: () {
                if (temporary && ret == null) return setSheet(() => problem = 'اختر تاريخ العودة المتوقَّع');
                Navigator.pop(ctx, true);
              },
            ),
          ])),
        );
      },
    ),
  );
  if (ok != true) return;
  final parts = choice.split('/');
  final state = parts.first;
  final pause = parts.length > 1 ? parts[1] : null;
  final back = choice == 'paused/temporary' && ret != null ? _ymd(ret!) : null;
  // عند الاتصال يُحفظ مباشرة فيظهر أثره فوراً ويُعرض أي رفض؛ ودون اتصال يُحفظ في الطابور ويُرسل لاحقاً
  try {
    await ref.read(apiProvider).setEnrollmentState(enrollmentId, state, pause, back, reason.text.trim());
    ref.read(dataVersionProvider.notifier).bump();
    unawaited(ref.read(syncProvider.notifier).syncNow(force: true));
    if (context.mounted) showToast(context, 'حُفظت الحالة: ${enrollmentStateLabels[choice]}');
    return;
  } on ApiError catch (e) {
    if (e.code != 'network') {
      if (context.mounted) showToast(context, e.message, error: true);
      return;
    }
  } catch (_) {}
  try {
    await ref.read(offlineActionsProvider).setEnrollmentState(
          circleId: circleId,
          enrollmentId: enrollmentId,
          state: state,
          pauseReason: pause,
          expectedReturn: back,
          reason: reason.text.trim(),
        );
    if (context.mounted) showToast(context, 'حُفظت وتُرسل عند الاتصال');
  } catch (e) {
    if (context.mounted) showToast(context, 'تعذّر الحفظ', error: true);
  }
}
