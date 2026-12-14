import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/snapshot_delta.dart';

void main() {
  final old = {
    'id': 'a',
    '_stamp': 'one',
    'students': ['test'],
  };
  final index = SnapshotIndex({
    'circles': [
      old,
      {'id': 'removed', '_stamp': 'two'},
    ],
  });
  test(
    'use authorized order, refresh metadata and discard revoked circles',
    () {
      final added = {'id': 'new', '_stamp': 'three'};
      final result = index.combine({
        'today': 'new',
        'circles': [
          added,
          {'id': 'a', '_stamp': 'one', '_same': true},
        ],
      });
      expect(result, {
        'today': 'new',
        'circles': [added, old],
      });
      expect(index.combine({'circles': []}), {'circles': []});
    },
  );
  test('unknown or mismatching references require full refresh', () {
    for (final id in ['a', 'unknown']) {
      expect(
        index.combine({
          'circles': [
            {'id': id, '_stamp': 'bad', '_same': true},
          ],
        }),
        isNull,
      );
    }
  });
}
