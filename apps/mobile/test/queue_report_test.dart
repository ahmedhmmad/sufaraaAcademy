import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/queue_report.dart';

void main() {
  final pending = (user: 'u', count: 1, oldest: DateTime.utc(2026));
  const empty = (user: 'u', count: 0, oldest: null);
  test(
    'a delayed push heartbeat cannot overwrite the post-save count',
    () async {
      final q = QueueReports();
      final gate = Completer<bool>();
      final sent = <int>[];
      final before = q.send(pending, () {
        sent.add(1);
        return gate.future;
      });
      expect(q.needsUpdate(empty), isTrue);
      final after = q.send(empty, () async {
        sent.add(0);
        return false;
      });
      await Future<void>.delayed(Duration.zero);
      expect(sent, [1]);
      gate.complete(false);
      await Future.wait([before, after]);
      expect(sent, [1, 0]);
      expect(q.needsUpdate(empty), isFalse);
      expect(q.needsUpdate((user: 'other', count: 0, oldest: null)), isTrue);
    },
  );
  test(
    'same count with another oldest operation, failed reports and revocation',
    () async {
      final q = QueueReports();
      await q.send(pending, () async => false);
      expect(q.needsUpdate(pending), isFalse);
      expect(
        q.needsUpdate((user: 'u', count: 1, oldest: DateTime.utc(2027))),
        isTrue,
      );
      await expectLater(
        q.send(empty, () async => throw StateError('offline')),
        throwsStateError,
      );
      expect(q.needsUpdate(empty), isTrue);
      expect(await q.send(empty, () async => true), isTrue);
      expect(q.needsUpdate(empty), isTrue);
      await q.send(empty, () async => false);
      expect(q.needsUpdate(empty), isFalse);
    },
  );
}
