import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/work_void.dart';
import 'package:sufaraa_app/data/outbox_op.dart';

// إلغاء عمل أُنشئ على الجهاز في كل حالات الطابور.
OutboxOp create({String status = 'pending', int attempts = 0, Map<String, dynamic>? result}) => OutboxOp(
      seq: 1,
      opId: 'create1',
      opType: OutboxOp.workCreate,
      payload: const {'p_kind': 'review'},
      status: status,
      createdAt: DateTime.utc(2026, 12, 8),
      attempts: attempts,
      result: result,
    );

OutboxOp voidOp(Map<String, dynamic> payload) => OutboxOp(
      seq: 2,
      opId: 'void1',
      opType: OutboxOp.workVoid,
      payload: payload,
      status: 'pending',
      createdAt: DateTime.utc(2026, 12, 8),
    );

final appliedResult = {
  'op_id': 'create1',
  'status': 'applied',
  'row': {'id': 'srv1', 'version': 3, 'progress': {}},
};

void main() {
  test('لم يُرسل قط: يُحذف من الطابور (لا حمولة إلغاء)', () {
    expect(deviceWorkVoidPayload(create(), 'خطأ'), isNull);
  });

  test('مطبَّق: إلغاء بمعرّف الخادم وإصداره', () {
    final p = deviceWorkVoidPayload(create(status: 'applied', attempts: 1, result: appliedResult), 'خطأ');
    expect(p, {'p_work': 'srv1', 'p_reason': 'خطأ', 'p_expected_version': 3, 'p_work_op': 'create1'});
  });

  test('قيد الإرسال: إلغاء ينتظر معرّف الخادم', () {
    final p = deviceWorkVoidPayload(create(attempts: 1), 'خطأ');
    expect(p, {'p_reason': 'خطأ', 'p_work_op': 'create1'});
  });

  test('مطبَّق بلا معرّف مقروء: ينتظر كالمرسَل', () {
    final p = deviceWorkVoidPayload(create(status: 'applied', attempts: 1, result: {'status': 'applied'}), 'خطأ');
    expect(p, {'p_reason': 'خطأ', 'p_work_op': 'create1'});
  });

  group('قبل الإرسال', () {
    final v = voidOp({'p_reason': 'خطأ', 'p_work_op': 'create1'});

    test('الإنشاء لم يُطبَّق بعد: الإلغاء ينتظر', () {
      expect(resolveWorkVoid(v, create(attempts: 1)), isA<VoidWait>());
    });

    test('الإنشاء طُبِّق: يُرسل بالمعرّف المحلول', () {
      final r = resolveWorkVoid(v, create(status: 'applied', attempts: 1, result: appliedResult));
      expect(r, isA<VoidSend>());
      expect((r as VoidSend).payload, {'p_reason': 'خطأ', 'p_work_op': 'create1', 'p_work': 'srv1', 'p_expected_version': 3});
    });

    for (final s in ['rejected', 'invalid', 'conflict', 'dismissed']) {
      test('الإنشاء انتهى $s: لا شيء يُلغى', () {
        expect(resolveWorkVoid(v, create(status: s, attempts: 1)), isA<VoidDrop>());
      });
    }

    test('إلغاء عادي أو محلول: يُرسل كما هو', () {
      final plain = voidOp({'p_work': 'w1', 'p_reason': 'x', 'p_expected_version': 2});
      expect((resolveWorkVoid(plain, null) as VoidSend).payload, plain.payload);
    });
  });

  test('الدفعة تتوقف قبل الإلغاء المنتظِر وتحفظ الترتيب', () {
    final c = create(attempts: 1);
    final v = voidOp({'p_reason': 'خطأ', 'p_work_op': 'create1'});
    final plan = planBatch([c, v], {'create1': c});
    expect(plan.send.map((o) => o.opId), ['create1']);
    expect(plan.drop, isEmpty);
    // الجولة التالية بعد تطبيق الإنشاء
    final done = create(status: 'applied', attempts: 1, result: appliedResult);
    final plan2 = planBatch([v], {'create1': done});
    expect(plan2.send.single.payload['p_work'], 'srv1');
    expect(plan2.resolved.single.opId, 'void1');
  });
  test('الإنشاء يحتاج انتباهاً: الإلغاء يُتخطى ولا يوقف العمليات الأخرى', () {
    final c = create(status: 'needs_attention', attempts: 20);
    final v = voidOp({'p_reason': 'خطأ', 'p_work_op': 'create1'});
    final other = OutboxOp(seq: 3, opId: 'other', opType: OutboxOp.studentAttendance, payload: const {}, status: 'pending', createdAt: DateTime.utc(2026, 12, 8));
    expect(resolveWorkVoid(v, c), isA<VoidSkip>());
    final plan = planBatch([v, other], {'create1': c});
    expect(plan.send.map((o) => o.opId), ['other']);
    expect(plan.drop, isEmpty);
  });

  test('مطبَّق بلا row (تكرار لمرفوض): الإلغاء يسقط', () {
    final c = create(status: 'applied', attempts: 1, result: {'status': 'duplicate', 'original_status': 'rejected'});
    final v = voidOp({'p_reason': 'خطأ', 'p_work_op': 'create1'});
    expect(resolveWorkVoid(v, c), isA<VoidDrop>());
  });

  test('الإلغاء المتخطى لا يمنع تنزيل اللقطة، والمنتظِر أو غيره يمنعه', () {
    final v = voidOp({'p_reason': 'خطأ', 'p_work_op': 'create1'});
    expect(onlySkippedVoids([v], {'create1': create(status: 'needs_attention', attempts: 20)}), isTrue);
    expect(onlySkippedVoids([], const {}), isTrue);
    expect(onlySkippedVoids([v], {'create1': create(attempts: 1)}), isFalse);
    final other = OutboxOp(seq: 3, opId: 'other', opType: OutboxOp.studentAttendance, payload: const {}, status: 'pending', createdAt: DateTime.utc(2026, 12, 8));
    expect(onlySkippedVoids([v, other], {'create1': create(status: 'needs_attention', attempts: 20)}), isFalse);
  });
}
