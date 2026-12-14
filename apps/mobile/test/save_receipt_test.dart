import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/save_receipt.dart';
import 'package:sufaraa_app/data/outbox_op.dart';

void main() {
  OutboxOp op(String status, {Map<String, dynamic>? result}) => OutboxOp(
    seq: 1,
    opId: 'work',
    opType: OutboxOp.workCreate,
    payload: {},
    status: status,
    createdAt: DateTime.utc(2026),
    result: result,
  );

  for (final status in ['applied', 'rejected', 'invalid', 'conflict']) {
    test('replay keeps original $status even after lost response', () {
      expect(
        syncResultStatus({'status': 'duplicate', 'original_status': status}),
        status,
      );
    });
  }
  test('no receipt or incomplete reply cannot confirm a save', () async {
    expect(syncResultStatus({'status': 'duplicate'}), 'invalid');
    expect(syncResultStatus({}), 'retry_later');
    expect(
      (await saveReceipt(['x'], (_) async => null, (_) => false)).state,
      SaveState.unknown,
    );
    expect(
      (await saveReceipt(['x'], (_) async => null, (id) => id == 'x')).state,
      SaveState.confirmed,
    );
  });
  test('only operations for this save matter', () async {
    final rows = {
      'work': op('applied'),
      'other': op('conflict'),
      'attendance': op('applied'),
    };
    Future<SaveReceipt> check() => saveReceipt(
      ['attendance', 'work'],
      (id) async => rows[id],
      (_) => false,
    );
    expect((await check()).state, SaveState.confirmed);
    rows['work'] = op('pending');
    expect((await check()).state, SaveState.pending);
    for (final status in [
      'invalid',
      'rejected',
      'conflict',
      'needs_attention',
    ]) {
      rows['attendance'] = op(status);
      expect((await check()).state, SaveState.review);
      expect((await check()).problem?.status, status);
    }
    rows['attendance'] = op('applied');
    rows['work'] = op(
      'applied',
      result: {'status': 'duplicate', 'original_status': 'rejected'},
    );
    expect((await check()).state, SaveState.unknown);
  });
}
