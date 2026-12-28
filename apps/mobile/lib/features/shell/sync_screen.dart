import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../today/work_screen.dart';
import '../../core/offline_actions.dart';
import '../../core/providers.dart';
import '../../core/quran.dart';
import '../../core/sync.dart';
import '../../data/api.dart';
import '../../data/local_views.dart';
import '../../data/outbox_op.dart';
import '../../theme/brand.dart';
import '../../widgets/common.dart';

final _opsProvider = FutureProvider<List<OutboxOp>>((ref) async {
  ref.watch(dataVersionProvider);
  ref.watch(syncProvider.select((s) => (s.queued, s.review, s.syncing)));
  final store = await ref.watch(storeProvider.future);
  if (store == null) return const [];
  return (await store.ops()).where((o) => o.isQueued || o.needsReview).toList();
});

const _opLabels = {
  OutboxOp.teacherAttendance: 'إقرار حضورك',
  OutboxOp.studentAttendance: 'حضور الطلاب',
  OutboxOp.workCreate: 'رصد عمل',
  OutboxOp.workVoid: 'إلغاء عمل',
  OutboxOp.workUpdate: 'تعديل عمل',
  OutboxOp.examScores: 'رصد درجات اختبار',
  OutboxOp.enrollmentState: 'حالة تسجيل طالب',
  OutboxOp.circleActivity: 'نشاط للحلقة',
  OutboxOp.studentAttendanceClear: 'إلغاء حضور طالب',
  OutboxOp.weeklyAttendance: 'حضور الأسبوع',
  OutboxOp.courseWeek: 'أسبوع الدورة',
};

/// «العمليات المعلّقة» (50 §6-10، spec/53 §2.1): ما حُفظ على الجهاز ولم يُرسل، والتعارض (ف-4)، والمرفوض بسببه.
/// لا يُحذف شيء دون علمك: المرفوض نسخته في الخادم يراها مشرف المركز ويعيده باسمه (D11).
class SyncScreen extends ConsumerWidget {
  const SyncScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncProvider);
    final ops = ref.watch(_opsProvider);
    final views = ref.watch(localViewsProvider).value;
    return Scaffold(
      body: Column(children: [
        AppHeader(title: 'المزامنة', onBack: () => context.pop()),
        Expanded(
          child: RefreshIndicator(
            color: Brand.gold,
            onRefresh: () => ref.read(syncProvider.notifier).syncNow(force: true),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              CardBox(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Icon(sync.offline ? Icons.cloud_off_outlined : Icons.cloud_done_outlined,
                        color: sync.offline ? StatusColors.warn.fg : StatusColors.ok.fg),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        sync.syncing
                            ? 'جارٍ الإرسال…'
                            : sync.offline
                                ? 'لا اتصال الآن: ما تحفظه يبقى على الجهاز ويُرسل عند عودة الإنترنت'
                                : 'متصل',
                        style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  _Line('بانتظار الإرسال', '${sync.queued}'),
                  if (sync.lastSyncAt != null) _Line('آخر إرسال', _when(sync.lastSyncAt!)),
                  if (sync.snapshotAt != null) _Line('آخر تحديث للبيانات', _when(sync.snapshotAt!)),
                  const SizedBox(height: 12),
                  PrimaryButton(
                    label: 'أرسل الآن',
                    busy: sync.syncing,
                    onPressed: () => ref.read(syncProvider.notifier).syncNow(force: true),
                  ),
                ]),
              ),
              if (sync.othersPending > 0) ...[
                const SizedBox(height: 12),
                CardBox(
                  color: Brand.goldSoft,
                  child: Text(
                    'على هذا الجهاز ${sync.othersPending} عمليات معلّقة لمستخدم آخر. تُرسل عندما يدخل صاحبها؛ لا تُعرض ولا تُرسل باسمك.',
                    style: const TextStyle(color: Brand.goldText),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              ...ops.when(
                loading: () => [const Padding(padding: EdgeInsets.all(24), child: AsyncBody.loading())],
                error: (e, _) => [AsyncBody.error(e)],
                data: (list) => list.isEmpty
                    ? [const AsyncBody.empty('لا عمليات معلّقة: كل ما سجّلته وصل إلى الخادم')]
                    : [for (final o in list) _OpCard(op: o, views: views)],
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  static String _when(DateTime t) => '${arabicDay(t)} ${hhmm(t.toIso8601String())}';
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(children: [
          Text('$label :', style: const TextStyle(color: Brand.goldText, fontWeight: FontWeight.w500)),
          const SizedBox(width: 6),
          Expanded(child: Text(value, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700))),
        ]),
      );
}

class _OpCard extends ConsumerWidget {
  const _OpCard({required this.op, required this.views});
  final OutboxOp op;
  final LocalViews? views;

  String get _detail {
    final p = op.payload;
    final parts = <String>[
      if (op.workDate != null) arabicDay(dateOnly(op.workDate!)),
      if (views?.circleName(op.circleId) != null) views!.circleName(op.circleId)!,
      if (op.opType == OutboxOp.examScores && views?.examTitle(p['p_exam'] as String) != null) views!.examTitle(p['p_exam'] as String)!,
      if (op.opType == OutboxOp.studentAttendance) '${(p['p_items'] as List).length} طالب',
      if (op.opType == OutboxOp.weeklyAttendance || op.opType == OutboxOp.courseWeek) '${(p['p_items'] as List).length} طالب · الأسبوع المنتهي ${p['p_week_end']}',
      if (op.opType == OutboxOp.workCreate) '${workKinds[p['p_kind']] ?? ''} · ${formatPages(((p['p_quarters'] as num?) ?? 0) / 4)} صفحة',
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.read(offlineActionsProvider);
    final err = op.error;
    final reason = (err?['details'] as Map?)?['reason'] as String?;
    final message = err == null ? null : ApiError(err['code'] as String? ?? 'internal', reason: reason, details: (err['details'] as Map?)?.cast<String, dynamic>()).message;
    final (StatusColor color, String state) = switch (op.status) {
      'conflict' => (StatusColors.warn, 'تعارض: غيّره غيرك بعد آخر تحديث'),
      'rejected' => (StatusColors.bad, 'رفضه الخادم، وأُحيل إلى مشرف المركز'),
      'invalid' => (StatusColors.bad, 'بيانات غير صالحة'),
      'needs_attention' => (StatusColors.warn, 'تعذّر إرساله مرات كثيرة'),
      _ => (StatusColors.info, op.attempts > 0 ? 'بانتظار الإرسال (محاولة ${op.attempts})' : 'بانتظار الإرسال'),
    };

    Future<void> run(Future<void> Function() f) async {
      try {
        await f();
      } catch (e) {
        if (context.mounted) showToast(context, ApiError.from(e).message, error: true);
      }
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: CardBox(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: color.fg, shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Expanded(child: Text(_opLabels[op.opType] ?? op.opType, style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w700))),
            Text(hhmm(op.createdAt.toIso8601String()), style: const TextStyle(color: Brand.inkMuted, fontSize: 12)),
          ]),
          if (_detail.isNotEmpty) Text(_detail, style: const TextStyle(color: Brand.inkMuted, fontSize: 13)),
          const SizedBox(height: 6),
          Text(state, style: TextStyle(color: color.fg, fontWeight: FontWeight.w700, fontSize: 13)),
          if (message != null) Text(message, style: const TextStyle(color: Brand.ink, fontSize: 13)),
          if (op.status == 'conflict') ...[
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: OutlineBtn(label: 'إبقاء ما في الخادم', onPressed: () => run(() => actions.keepServer(op)))),
              const SizedBox(width: 8),
              Expanded(child: PrimaryButton(label: 'إرسال قيمتي', onPressed: () => run(() => actions.resendMine(op)))),
            ]),
          ],
          if (op.status == 'rejected' || op.status == 'invalid') ...[
            const SizedBox(height: 8),
            if(op.opType==OutboxOp.workCreate && op.circleId!=null && op.payload['p_student'] is String)
              OutlineBtn(label:'مراجعة وتصحيح',onPressed:() => run(()async{
                if(op.workDate!=ref.read(selectedYmdProvider)){
                  showToast(context,'اختر تاريخ التسجيل في الحلقة أولًا ثم عد للتصحيح.',error:true);
                  return;
                }
                final corrected=await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>WorkScreen(
                  circleId:op.circleId!,studentId:op.payload['p_student'] as String,correction:op.payload)));
                if(corrected==true && context.mounted)await actions.dismiss(op);
              })),
            OutlineBtn(label: 'اطّلعت', onPressed: () => run(() => actions.dismiss(op))),
          ],
          if (op.status == 'needs_attention') ...[
            const SizedBox(height: 8),
            PrimaryButton(label: 'أعد المحاولة', onPressed: () => run(() => actions.retry(op))),
          ],
        ]),
      ),
    );
  }
}

/// شريط الحالة فوق التبويبات: يظهر عند وجود معلّق أو انقطاع أو ما يحتاج قرارك، ويفتح «المزامنة».
class SyncBanner extends ConsumerWidget {
  const SyncBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(syncProvider);
    if (s.queued == 0 && s.review == 0 && !s.offline) return const SizedBox.shrink();
    final (StatusColor color, String text) = s.review > 0
        ? (StatusColors.bad, '${s.review} عمليات تحتاج مراجعتك')
        : s.syncing
            ? (StatusColors.info, 'جارٍ إرسال ${s.queued} عمليات…')
            : s.offline
                ? (StatusColors.warn, s.queued > 0 ? 'غير متصل · ${s.queued} بانتظار الإرسال' : 'غير متصل · تعمل من آخر تحديث')
                : (StatusColors.info, '${s.queued} بانتظار الإرسال');
    return Material(
      color: color.bg,
      child: InkWell(
        onTap: () => context.push('/sync'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(children: [
            Icon(s.offline ? Icons.cloud_off_outlined : Icons.cloud_upload_outlined, size: 18, color: color.fg),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: TextStyle(color: color.fg, fontWeight: FontWeight.w700, fontSize: 13))),
            Icon(Icons.chevron_left, size: 18, color: color.fg),
          ]),
        ),
      ),
    );
  }
}
