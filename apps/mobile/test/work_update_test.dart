import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/work_void.dart';
import 'package:sufaraa_app/data/outbox_op.dart';

// تعديل عمل مرصود (work.update) في كل حالات الطابور، بنفس قواعد الإلغاء.
OutboxOp create({String status = 'pending', int attempts = 0, Map<String, dynamic>? result}) => OutboxOp(
      seq: 1,
      opId: 'create1',
      opType: OutboxOp.workCreate,
      payload: const {'p_kind': 'review', 'p_quarters': 2, 'p_start_idx': 1, 'p_end_idx': 5, 'p_note': null, 'p_client_op_id': 'create1'},
      status: status,
      createdAt: DateTime.utc(2026, 12, 8),
      attempts: attempts,
      result: result,
    );

OutboxOp updateOp(Map<String, dynamic> payload, {int seq = 2}) => OutboxOp(
      seq: seq,
      opId: 'upd$seq',
      opType: OutboxOp.workUpdate,
      payload: payload,
      status: 'pending',
      createdAt: DateTime.utc(2026, 12, 8),
    );

final appliedResult = {
  'op_id': 'create1',
  'status': 'applied',
  'row': {'id': 'srv1', 'version': 3},
};

const WorkEdit edit = (quarters: 8.0, start: 10, end: 20, clearPosition: false, note: ' ممتاز ');
const devWork = {'id': 'op:create1', 'op_id': 'create1'};

void main() {
  test('حمولة التعديل كمعاملات update_work', () {
    expect(workEditPayload(edit), {'p_quarters': 8.0, 'p_start_idx': 10, 'p_end_idx': 20, 'p_clear_position': false, 'p_note': 'ممتاز'});
    expect(workEditPayload((quarters: 4.0, start: null, end: null, clearPosition: true, note: '')),
        {'p_quarters': 4.0, 'p_start_idx': null, 'p_end_idx': null, 'p_clear_position': true, 'p_note': ''});
  });

  test('عمل الخادم: تعديل بالإصدار المقروء', () {
    final p = planWorkUpdate({'id': 'w1', 'version': 2}, null, edit);
    expect(p, isA<UpdateEnqueue>());
    expect((p as UpdateEnqueue).payload, {...workEditPayload(edit), 'p_work': 'w1', 'p_expected_version': 2});
  });

  test('إنشاء لم يُرسل قط: تُعاد كتابة حمولته في مكانها', () {
    final p = planWorkUpdate(devWork, create(), edit);
    expect(p, isA<UpdateRewriteCreate>());
    expect((p as UpdateRewriteCreate).payload,
        {'p_kind': 'review', 'p_quarters': 8.0, 'p_start_idx': 10, 'p_end_idx': 20, 'p_note': 'ممتاز', 'p_client_op_id': 'create1'});
    final cleared = planWorkUpdate(devWork, create(), (quarters: 4.0, start: null, end: null, clearPosition: true, note: '')) as UpdateRewriteCreate;
    expect([cleared.payload['p_start_idx'], cleared.payload['p_end_idx'], cleared.payload['p_note']], [null, null, null]);
  });

  test('إنشاء مطبَّق: تعديل بمعرّف الخادم وإصداره من نتيجته', () {
    final p = planWorkUpdate(devWork, create(status: 'applied', attempts: 1, result: appliedResult), edit) as UpdateEnqueue;
    expect(p.payload, {...workEditPayload(edit), 'p_work': 'srv1', 'p_expected_version': 3, 'p_work_op': 'create1'});
  });

  test('إنشاء مطبَّق وعُدّل بعده: الإصدار الأحدث المعروض يغلب', () {
    final p = planWorkUpdate({...devWork, 'version': 4}, create(status: 'applied', attempts: 1, result: appliedResult), edit) as UpdateEnqueue;
    expect(p.payload['p_expected_version'], 4);
  });

  test('إنشاء قيد الإرسال: تعديل يحمل p_work_op ويُحلّ قبل الإرسال', () {
    final p = planWorkUpdate(devWork, create(attempts: 1), edit) as UpdateEnqueue;
    expect(p.payload, {...workEditPayload(edit), 'p_work_op': 'create1'});
  });

  test('لم يبقَ الإنشاء في الطابور: لا شيء يُعدَّل', () {
    expect(planWorkUpdate(devWork, null, edit), isNull);
  });

  group('قبل الإرسال (كالإلغاء)', () {
    final u = updateOp({...workEditPayload(edit), 'p_work_op': 'create1'});

    test('الإنشاء لم يُطبَّق بعد: الدفعة تتوقف قبل التعديل', () {
      final c = create(attempts: 1);
      expect(resolveWorkVoid(u, c), isA<VoidWait>());
      expect(planBatch([c, u], {'create1': c}).send.map((o) => o.opId), ['create1']);
    });

    test('الإنشاء طُبِّق: يُرسل بالمعرّف المحلول ويُحفظ', () {
      final plan = planBatch([u], {'create1': create(status: 'applied', attempts: 1, result: appliedResult)});
      expect(plan.send.single.payload['p_work'], 'srv1');
      expect(plan.send.single.payload['p_expected_version'], 3);
      expect(plan.resolved.single.opId, u.opId);
    });

    test('الإنشاء يحتاج انتباهاً: التعديل يُتخطى ولا يوقف غيره ولا اللقطة', () {
      final c = create(status: 'needs_attention', attempts: 20);
      final other = OutboxOp(seq: 3, opId: 'other', opType: OutboxOp.studentAttendance, payload: const {}, status: 'pending', createdAt: DateTime.utc(2026, 12, 8));
      expect(planBatch([u, other], {'create1': c}).send.map((o) => o.opId), ['other']);
      expect(onlySkippedVoids([u], {'create1': c}), isTrue);
    });

    test('مطبَّق بلا row، أو انتهى مرفوضاً: التعديل يسقط', () {
      expect(planBatch([u], {'create1': create(status: 'applied', attempts: 1, result: {'status': 'duplicate'})}).drop.single.opId, u.opId);
      expect(planBatch([u], {'create1': create(status: 'rejected', attempts: 1)}).drop.single.opId, u.opId);
    });

    test('يشير إلى إنشاء لم يُحلّ معرّفه', () {
      expect(deviceWorkOp(u), 'create1');
      expect(deviceWorkOp(updateOp({'p_work': 'w1', 'p_work_op': 'create1'})), isNull, reason: 'محلول');
      expect(deviceWorkOp(updateOp({'p_work': 'w1'})), isNull);
    });
  });

  group('تعديلان متتاليان للعمل نفسه: سلسلة لا تخمين', () {
    OutboxOp prev({String status = 'pending', int attempts = 0, Map<String, dynamic>? result}) => OutboxOp(
          seq: 5,
          opId: 'upd5',
          opType: OutboxOp.workUpdate,
          payload: {...workEditPayload(edit), 'p_work': 'w1', 'p_expected_version': 2},
          status: status,
          createdAt: DateTime.utc(2026, 12, 8),
          attempts: attempts,
          result: result,
        );

    test('السابق لم يُرسل: يُدمج في مكانه بمرجعه وإصداره', () {
      final p = chainWorkUpdate({...workEditPayload(edit), 'p_work': 'w1', 'p_expected_version': 2}, prev());
      expect(p.mergeInto, 'upd5');
      expect(p.payload, {...workEditPayload(edit), 'p_work': 'w1', 'p_expected_version': 2});
    });

    test('السابق أُرسل: التالي يُسلسَل بـ p_after_op بلا إصدار مخمَّن', () {
      final p = chainWorkUpdate({...workEditPayload(edit), 'p_work': 'w1', 'p_expected_version': 2}, prev(attempts: 1));
      expect(p.mergeInto, isNull);
      expect(p.payload, {...workEditPayload(edit), 'p_work': 'w1', 'p_expected_version': 2, 'p_after_op': 'upd5'}, reason: 'الإصدار المعروض احتياط إن فشل السابق');
      expect(deviceWorkOp(updateOp(p.payload)), 'upd5');
    });

    test('لا سابق: كما هو', () {
      final p = chainWorkUpdate({'p_work': 'w1', 'p_expected_version': 2}, null);
      expect([p.mergeInto, p.payload], [null, {'p_work': 'w1', 'p_expected_version': 2}]);
    });

    final next = updateOp({...workEditPayload(edit), 'p_work_op': 'create1', 'p_after_op': 'upd5'}, seq: 6);

    test('السابق قيد الإرسال: ينتظر؛ ويحتاج انتباهاً: يُتخطى؛ وانتهى بلا row: يسقط', () {
      expect(resolveWorkVoid(next, prev(attempts: 1)), isA<VoidWait>());
      expect(resolveWorkVoid(next, prev(status: 'needs_attention', attempts: 20)), isA<VoidSkip>());
      // السابق تعديل فشل: العمل باقٍ في الخادم، فلا يسقط؛ يُرسل بلا سلسلة ويُراجَع تعارضه كالمعتاد
      for (final failed in [prev(status: 'conflict', attempts: 1), prev(status: 'dismissed', attempts: 1), prev(status: 'applied', attempts: 1, result: {'status': 'duplicate'})]) {
        final r = resolveWorkVoid(next, failed);
        expect(r, isA<VoidSend>(), reason: failed.status);
        expect((r as VoidSend).payload.containsKey('p_after_op'), isFalse);
      }
    });

    test('السابق طُبِّق: الإصدار والمعرّف من نتيجته، ويُزال p_after_op', () {
      final r = resolveWorkVoid(next, prev(status: 'applied', attempts: 1, result: {'row': {'id': 'srv1', 'version': 4}})) as VoidSend;
      expect(r.resolved, isTrue);
      expect(r.payload, {...workEditPayload(edit), 'p_work_op': 'create1', 'p_work': 'srv1', 'p_expected_version': 4});
      final plan = planBatch([next], {'upd5': prev(status: 'applied', attempts: 1, result: {'row': {'id': 'srv1', 'version': 4}})});
      expect(plan.send.single.payload['p_expected_version'], 4);
    });
  });

  group('إلغاء عمل له تعديل في الطابور لم يُطبَّق', () {
    OutboxOp upd({int attempts = 0, String status = 'pending', Map<String, dynamic>? extra}) => OutboxOp(
          seq: 7,
          opId: 'upd7',
          opType: OutboxOp.workUpdate,
          payload: {...workEditPayload(edit), 'p_work': 'w1', 'p_expected_version': 2, ...?extra},
          status: status,
          createdAt: DateTime.utc(2026, 12, 8),
          attempts: attempts,
        );
    final base = {'p_work': 'w1', 'p_reason': 'خطأ', 'p_expected_version': 2};

    test('لا تعديل: كما هو', () {
      final c = chainWorkVoid(base, null);
      expect([c.cancel, c.payload], [null, base]);
    });

    test('التعديل لم يُرسل قط: يُحذف، والإلغاء بالإصدار المعروض', () {
      final c = chainWorkVoid(base, upd());
      expect(c.cancel, 'upd7');
      expect(c.payload, base);
    });

    test('التعديل المحذوف كان مسلسلاً: الإلغاء يرث سلسلته', () {
      final c = chainWorkVoid(base, upd(extra: {'p_after_op': 'upd3'}));
      expect(c.cancel, 'upd7');
      expect(c.payload, {'p_work': 'w1', 'p_reason': 'خطأ', 'p_expected_version': 2, 'p_after_op': 'upd3'});
    });

    test('التعديل أُرسل: الإلغاء يُسلسَل بعده ويُحلّ إصداره من نتيجته', () {
      final c = chainWorkVoid(base, upd(attempts: 1));
      expect(c.cancel, isNull);
      expect(c.payload, {'p_work': 'w1', 'p_reason': 'خطأ', 'p_expected_version': 2, 'p_after_op': 'upd7'});
      final v = OutboxOp(seq: 8, opId: 'v8', opType: OutboxOp.workVoid, payload: c.payload, status: 'pending', createdAt: DateTime.utc(2026, 12, 8));
      expect(deviceWorkOp(v), 'upd7');
      expect(resolveWorkVoid(v, upd(attempts: 1)), isA<VoidWait>());
      expect(resolveWorkVoid(v, upd(status: 'needs_attention', attempts: 20)), isA<VoidSkip>());
      expect((resolveWorkVoid(v, upd(status: 'conflict', attempts: 1)) as VoidSend).payload, {'p_work': 'w1', 'p_reason': 'خطأ', 'p_expected_version': 2},
          reason: 'التعديل فشل: الإلغاء بالإصدار المعروض، والخادم يقرّر');
      final applied = OutboxOp(seq: 7, opId: 'upd7', opType: OutboxOp.workUpdate, payload: const {}, status: 'applied', createdAt: DateTime.utc(2026, 12, 8), result: {'row': {'id': 'w1', 'version': 5}});
      expect((resolveWorkVoid(v, applied) as VoidSend).payload, {'p_work': 'w1', 'p_reason': 'خطأ', 'p_expected_version': 5});
    });
  });

  test('تعديل فشل وما بعده يشير إلى إنشاء على الجهاز: يُحلّ معرّفه من الإنشاء ثم يُرسل', () {
    final failed = OutboxOp(seq: 5, opId: 'upd5', opType: OutboxOp.workUpdate, payload: const {'p_work_op': 'create1'}, status: 'conflict', createdAt: DateTime.utc(2026, 12, 8), attempts: 1);
    final next = updateOp({...workEditPayload(edit), 'p_work_op': 'create1', 'p_after_op': 'upd5'}, seq: 6);
    final plan = planBatch([next], {'upd5': failed, 'create1': create(status: 'applied', attempts: 1, result: appliedResult)});
    expect(plan.send.single.payload, {...workEditPayload(edit), 'p_work_op': 'create1', 'p_work': 'srv1', 'p_expected_version': 3});
    expect(plan.drop, isEmpty);
    expect(workRefOps(next), ['upd5', 'create1'], reason: 'sync يحمّل كليهما');
  });

  test('إعادة الإرسال تعيد توجيه كل اعتماد على العملية القديمة (N2)', () {
    final v = updateOp({'p_reason': 'x', 'p_work_op': 'create1', 'p_after_op': 'upd5'});
    expect(dependsOn(v, 'create1'), isTrue);
    expect(dependsOn(v, 'upd5'), isTrue);
    expect(dependsOn(updateOp({'p_work': 'w1', 'p_work_op': 'create1'}), 'create1'), isFalse, reason: 'محلول');
    expect(repoint(v.payload, 'create1', 'new1'), {'p_reason': 'x', 'p_work_op': 'new1', 'p_after_op': 'upd5'});
    expect(repoint(v.payload, 'upd5', 'new5'), {'p_reason': 'x', 'p_work_op': 'create1', 'p_after_op': 'new5'});
  });
}
