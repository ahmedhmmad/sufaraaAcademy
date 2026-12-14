import '../data/outbox_op.dart';
import 'attendance_tap.dart';

/// A replay is a receipt for the original outcome, including a refusal.
String syncResultStatus(Map<String, dynamic> result) {
  final status = result['status'];
  if (status != 'duplicate') return status is String ? status : 'retry_later';
  return switch (result['original_status']) {
    'applied' => 'applied',
    'conflict' => 'conflict',
    'rejected' => 'rejected',
    _ => 'invalid',
  };
}

enum SaveState { confirmed, pending, review, unknown }

typedef SaveReceipt = ({SaveState state, OutboxOp? problem});

/// Only receipts for this submission count. A snapshot can prune applied rows.
Future<SaveReceipt> saveReceipt(
  Iterable<String> ids,
  Future<OutboxOp?> Function(String) lookup,
  bool Function(String) confirmed,
) async {
  var pending = false;
  var unknown = ids.isEmpty;
  for (final id in ids) {
    final op = await lookup(id);
    if (op == null) {
      if (!confirmed(id)) unknown = true;
    } else if (op.needsReview) {
      return (state: SaveState.review, problem: op);
    } else if (op.status == 'pending') {
      pending = true;
    } else if (op.status != 'applied' ||
        (op.result?['status'] == 'duplicate' &&
            syncResultStatus(op.result!) != 'applied') ||
        skippedAttendanceError(op.opType, op.result ?? const {}) != null) {
      unknown = true;
    }
  }
  return (
    state: unknown
        ? SaveState.unknown
        : pending
        ? SaveState.pending
        : SaveState.confirmed,
    problem: null,
  );
}
