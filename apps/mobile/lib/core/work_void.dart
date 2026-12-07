import '../data/outbox_op.dart';

/// إلغاء عمل أُنشئ على الجهاز في كل حالات الطابور (لم يُرسل، قيد الإرسال، مطبَّق).
/// نتيجة الإنشاء المطبَّق كما يحفظها sync.dart من /api/v1/sync/push: {op_id, status, row: work_with_progress}،
/// فمعرّف العمل وإصداره في result.row.id و result.row.version (وكذلك في الرد duplicate).
({String id, int? version})? appliedWork(OutboxOp? create) {
  if (create == null || create.status != 'applied') return null;
  final row = create.result?['row'];
  if (row is! Map || row['id'] is! String) return null;
  return (id: row['id'] as String, version: (row['version'] as num?)?.toInt());
}

/// حمولة إلغاء عمل أُنشئ على الجهاز، أو null إن لم يُرسل قط (يُحذف من الطابور بدل الإلغاء).
/// قيد الإرسال أو مطبَّق بلا معرّف مقروء: الإلغاء يحمل p_work_op فقط ويُحلّ معرّفه قبل الإرسال.
Map<String, dynamic>? deviceWorkVoidPayload(OutboxOp create, String reason) {
  if (create.status == 'pending' && create.attempts == 0) return null;
  final w = appliedWork(create);
  return {
    if (w != null) 'p_work': w.id,
    'p_reason': reason,
    if (w != null) 'p_expected_version': w.version,
    'p_work_op': create.opId,
  };
}

sealed class VoidResolution {}

/// يُرسل بهذه الحمولة (محلولة إن لزم).
class VoidSend extends VoidResolution {
  VoidSend(this.payload, {this.resolved = false});
  final Map<String, dynamic> payload;
  final bool resolved;
}

/// الإنشاء لم يُطبَّق بعد: الإلغاء ينتظر الجولة التالية (FIFO).
class VoidWait extends VoidResolution {}

/// الإنشاء انتهى دون تطبيق: لا شيء يُلغى.
class VoidDrop extends VoidResolution {}

/// الإنشاء يحتاج انتباهاً: الإلغاء يُتخطى في هذه الدفعة (يبقى معلّقاً) ولا يوقف العمليات الأخرى.
class VoidSkip extends VoidResolution {}

VoidResolution resolveWorkVoid(OutboxOp voidOp, OutboxOp? create) {
  final p = voidOp.payload;
  if (p['p_work'] != null || p['p_work_op'] == null) return VoidSend(p);
  final w = appliedWork(create);
  if (w != null) return VoidSend({...p, 'p_work': w.id, 'p_expected_version': w.version}, resolved: true);
  // لم يبقَ الإنشاء في الطابور، أو انتهى مرفوضاً/متعارضاً/مُخفى، أو مطبَّقاً بلا row (تكرار لمرفوض): لا عمل في الخادم يُلغى
  if (create == null || const ['applied', 'rejected', 'invalid', 'conflict', 'dismissed'].contains(create.status)) return VoidDrop();
  if (create.status == 'pending') return VoidWait();
  return VoidSkip(); // يحتاج انتباهاً أو حالة أخرى غير نهائية
}

/// خطة الدفعة: ما يُرسل (بالترتيب، وتتوقف قبل أول إلغاء منتظِر)، وما حُلّت حمولته (تُحفظ)، وما يُسقط محلياً.
({List<OutboxOp> send, List<OutboxOp> resolved, List<OutboxOp> drop}) planBatch(List<OutboxOp> batch, Map<String, OutboxOp> creates) {
  final send = <OutboxOp>[], resolved = <OutboxOp>[], drop = <OutboxOp>[];
  for (final o in batch) {
    if (o.opType != OutboxOp.workVoid) {
      send.add(o);
      continue;
    }
    final r = resolveWorkVoid(o, creates[o.payload['p_work_op']]);
    switch (r) {
      case VoidWait():
        return (send: send, resolved: resolved, drop: drop);
      case VoidSkip():
        continue;
      case VoidDrop():
        drop.add(o);
      case VoidSend(:final payload, resolved: final isResolved):
        final out = isResolved ? o.withPayload(payload) : o;
        if (isResolved) resolved.add(out);
        send.add(out);
    }
  }
  return (send: send, resolved: resolved, drop: drop);
}

/// المعلّق كله إلغاءات متخطاة (إنشاؤها يحتاج انتباهاً): لا يمنع تنزيل اللقطة،
/// فـ saveSnapshot لا يحذف إلا المطبَّق، والإنشاء والإلغاء باقيان.
bool onlySkippedVoids(List<OutboxOp> pending, Map<String, OutboxOp> creates) =>
    pending.every((o) => o.opType == OutboxOp.workVoid && resolveWorkVoid(o, creates[o.payload['p_work_op']]) is VoidSkip);
