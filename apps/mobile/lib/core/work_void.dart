import '../data/outbox_op.dart';

/// إلغاء عمل أو تعديله وقد أُنشئ على الجهاز، في كل حالات الطابور (لم يُرسل، قيد الإرسال، مطبَّق).
/// نتيجة الإنشاء المطبَّق كما يحفظها sync.dart من /api/v1/sync/push: {op_id, status, row: work_with_progress}،
/// فمعرّف العمل وإصداره في result.row.id و result.row.version (وكذلك في الرد duplicate).
({String id, int? version})? appliedWork(OutboxOp? create) {
  if (create == null || create.status != 'applied') return null;
  final row = create.result?['row'];
  if (row is! Map || row['id'] is! String) return null;
  return (id: row['id'] as String, version: (row['version'] as num?)?.toInt());
}

/// مرجع عمل أُنشئ على الجهاز وأُرسل: معرّف الخادم وإصداره إن عُرفا، ومعرّف عملية الإنشاء دائماً (يُحلّ قبل الإرسال).
/// null إن لم يُرسل قط (يُعدَّل أو يُحذف في الطابور نفسه).
Map<String, dynamic>? deviceWorkRef(OutboxOp create) {
  if (create.status == 'pending' && create.attempts == 0) return null;
  final w = appliedWork(create);
  return {
    if (w != null) 'p_work': w.id,
    if (w != null) 'p_expected_version': w.version,
    'p_work_op': create.opId,
  };
}

/// حمولة إلغاء عمل أُنشئ على الجهاز، أو null إن لم يُرسل قط (يُحذف من الطابور بدل الإلغاء).
/// قيد الإرسال أو مطبَّق بلا معرّف مقروء: الإلغاء يحمل p_work_op فقط ويُحلّ معرّفه قبل الإرسال.
Map<String, dynamic>? deviceWorkVoidPayload(OutboxOp create, String reason) {
  final ref = deviceWorkRef(create);
  return ref == null ? null : {...ref, 'p_reason': reason};
}

/// العملية التي ينتظرها إلغاء أو تعديل قبل إرساله، وإلا null: التعديل السابق للعمل نفسه (p_after_op، يُحلّ منه الإصدار)،
/// أو إنشاء العمل على الجهاز ما لم يُحلّ معرّفه (p_work_op).
String? deviceWorkOp(OutboxOp o) {
  if (o.opType != OutboxOp.workVoid && o.opType != OutboxOp.workUpdate) return null;
  if (o.payload['p_after_op'] is String) return o.payload['p_after_op'] as String;
  if (o.payload['p_work'] != null) return null;
  return o.payload['p_work_op'] as String?;
}

/// تعديل عمل مرصود (معاملات update_work).
typedef WorkEdit = ({double quarters, int? start, int? end, bool clearPosition, String? note});

/// الملاحظة الفارغة تمسحها في الخادم (nullif)، وnull تبقيها.
Map<String, dynamic> workEditPayload(WorkEdit e) => {
      'p_quarters': e.quarters,
      'p_start_idx': e.clearPosition ? null : e.start,
      'p_end_idx': e.clearPosition ? null : e.end,
      'p_clear_position': e.clearPosition,
      'p_note': e.note?.trim(),
    };

sealed class WorkUpdatePlan {}

/// الإنشاء لم يُرسل قط: تُعاد كتابة حمولته في مكانها.
class UpdateRewriteCreate extends WorkUpdatePlan {
  UpdateRewriteCreate(this.payload);
  final Map<String, dynamic> payload;
}

/// تُصفّ عملية work.update بهذه الحمولة.
class UpdateEnqueue extends WorkUpdatePlan {
  UpdateEnqueue(this.payload);
  final Map<String, dynamic> payload;
}

/// خطة تعديل عمل معروض [w]: عمل الخادم بإصداره المقروء، أو عمل أُنشئ على الجهاز ([create] عملية إنشائه).
/// null إن لم يبقَ الإنشاء في الطابور.
WorkUpdatePlan? planWorkUpdate(Map w, OutboxOp? create, WorkEdit e) {
  final edit = workEditPayload(e);
  if (w['op_id'] == null) return UpdateEnqueue({...edit, 'p_work': w['id'], 'p_expected_version': (w['version'] as num?)?.toInt()});
  if (create == null) return null;
  final ref = deviceWorkRef(create);
  if (ref == null) {
    final note = edit['p_note'] as String?;
    return UpdateRewriteCreate({
      ...create.payload,
      'p_quarters': e.quarters,
      'p_start_idx': edit['p_start_idx'],
      'p_end_idx': edit['p_end_idx'],
      'p_note': (note == null || note.isEmpty) ? null : note,
    });
  }
  // عُدّل بعد تطبيقه: الإصدار الأحدث المعروض (من نتيجة التعديل المطبَّق) يغلب إصدار الإنشاء
  final shown = (w['version'] as num?)?.toInt();
  return UpdateEnqueue({...edit, ...ref, if (ref['p_work'] != null && shown != null) 'p_expected_version': shown});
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

/// والتعديل (work.update) يُحلّ بالقواعد نفسها: لا يُرسل قبل تطبيق إنشائه، ويُتخطى إن احتاج الإنشاء انتباهاً، ويسقط إن لم يُطبَّق.
/// وتعديل مسلسل بعد تعديل سابق ([create] هو السابق): ينتظره بالقواعد نفسها، ويأخذ إصداره (ومعرّفه) من نتيجته المطبَّقة.
VoidResolution resolveWorkVoid(OutboxOp voidOp, OutboxOp? create) {
  final p = voidOp.payload;
  final chained = p['p_after_op'] != null;
  if (!chained && (p['p_work'] != null || p['p_work_op'] == null)) return VoidSend(p);
  final w = appliedWork(create);
  if (w != null) {
    return VoidSend({...p, 'p_work': p['p_work'] ?? w.id, 'p_expected_version': w.version}..remove('p_after_op'), resolved: true);
  }
  // مسلسل بعد تعديل انتهى دون تطبيق: العمل باقٍ في الخادم، فيُرسل بلا سلسلة بإصداره المعروض، والخادم يقرّر (تعارض يراجعه المعلم)
  if (chained && !(create != null && (create.status == 'pending' || create.status == 'needs_attention'))) {
    return VoidSend({...p}..remove('p_after_op'), resolved: true);
  }
  // لم يبقَ الإنشاء في الطابور، أو انتهى مرفوضاً/متعارضاً/مُخفى، أو مطبَّقاً بلا row (تكرار لمرفوض): لا عمل في الخادم يُلغى
  if (create == null || const ['applied', 'rejected', 'invalid', 'conflict', 'dismissed'].contains(create.status)) return VoidDrop();
  if (create.status == 'pending') return VoidWait();
  return VoidSkip(); // يحتاج انتباهاً أو حالة أخرى غير نهائية
}

/// خطة الدفعة: ما يُرسل (بالترتيب، وتتوقف قبل أول إلغاء منتظِر)، وما حُلّت حمولته (تُحفظ)، وما يُسقط محلياً.
({List<OutboxOp> send, List<OutboxOp> resolved, List<OutboxOp> drop}) planBatch(List<OutboxOp> batch, Map<String, OutboxOp> creates) {
  final send = <OutboxOp>[], resolved = <OutboxOp>[], drop = <OutboxOp>[];
  for (final o in batch) {
    if (o.opType != OutboxOp.workVoid && o.opType != OutboxOp.workUpdate) {
      send.add(o);
      continue;
    }
    var r = resolveWorkVoid(o, creates[deviceWorkOp(o)]);
    // أُزيلت السلسلة وبقي معرّف العمل مجهولاً: يُحلّ من إنشائه
    if (r is VoidSend && r.resolved && r.payload['p_work'] == null && r.payload['p_work_op'] != null) {
      final again = resolveWorkVoid(o.withPayload(r.payload), creates[r.payload['p_work_op']]);
      r = again is VoidSend ? VoidSend(again.payload, resolved: true) : again;
    }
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
    pending.every((o) => (o.opType == OutboxOp.workVoid || o.opType == OutboxOp.workUpdate) && resolveWorkVoid(o, creates[deviceWorkOp(o)]) is VoidSkip);

/// تعديل جديد لعمل له تعديل سابق في الطابور لم يُطبَّق بعد ([prev]): إن لم يُرسل السابق قط يُدمج فيه بمرجعه وإصداره
/// ([mergeInto])، وإلا يُسلسَل بعده بـ p_after_op ويُحلّ إصداره من نتيجة السابق عند الإرسال (لا تخمين يتعارض مع تعديل المعلم نفسه).
({String? mergeInto, Map<String, dynamic> payload}) chainWorkUpdate(Map<String, dynamic> payload, OutboxOp? prev) {
  if (prev == null) return (mergeInto: null, payload: payload);
  if (prev.status == 'pending' && prev.attempts == 0) {
    const refKeys = ['p_work', 'p_work_op', 'p_expected_version', 'p_after_op'];
    return (
      mergeInto: prev.opId,
      payload: {
        ...{for (final e in payload.entries) if (!refKeys.contains(e.key)) e.key: e.value},
        for (final k in refKeys) if (prev.payload.containsKey(k)) k: prev.payload[k],
      },
    );
  }
  return (mergeInto: null, payload: {...payload, 'p_after_op': prev.opId});
}

/// إلغاء عمل له تعديل في الطابور لم يُطبَّق ([prev]): إن لم يُرسل التعديل قط يُحذف ([cancel]) ويُلغى العمل بالإصدار المعروض،
/// وإلا يُسلسَل الإلغاء بعده بـ p_after_op ويُحلّ إصداره من نتيجته عند الإرسال (ينتظر، أو يُتخطى، أو يسقط كالتعديل).
({String? cancel, Map<String, dynamic> payload}) chainWorkVoid(Map<String, dynamic> payload, OutboxOp? prev) {
  if (prev == null) return (cancel: null, payload: payload);
  if (prev.status == 'pending' && prev.attempts == 0) {
    // التعديل المحذوف كان مسلسلاً بعد تعديل أُرسل: الإلغاء يرث سلسلته (الإصدار المعروض قديم)
    final after = prev.payload['p_after_op'];
    return (cancel: prev.opId, payload: after is String ? {...payload, 'p_after_op': after} : payload);
  }
  return (cancel: null, payload: {...payload, 'p_after_op': prev.opId});
}

/// كل العمليات التي يعتمد عليها إلغاء أو تعديل: التعديل السابق (p_after_op)، وإنشاؤه على الجهاز ما لم يُحلّ معرّفه.
List<String> workRefOps(OutboxOp o) {
  if (o.opType != OutboxOp.workVoid && o.opType != OutboxOp.workUpdate) return const [];
  final p = o.payload;
  return [
    if (p['p_after_op'] is String) p['p_after_op'] as String,
    if (p['p_work'] == null && p['p_work_op'] is String) p['p_work_op'] as String,
  ];
}

bool dependsOn(OutboxOp o, String opId) => workRefOps(o).contains(opId);

/// يعيد توجيه كل اعتماد على [from] إلى [to] (إعادة إرسال العملية التي يُعتمد عليها).
Map<String, dynamic> repoint(Map<String, dynamic> p, String from, String to) => {
      for (final e in p.entries) e.key: (const ['p_after_op', 'p_work_op'].contains(e.key) && e.value == from) ? to : e.value,
    };
