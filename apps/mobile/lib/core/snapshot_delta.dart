class SnapshotIndex {
  SnapshotIndex(Map<String, dynamic>? previous) {
    for (final c
        in (previous?['circles'] as List? ?? const [])
            .cast<Map<String, dynamic>>()) {
      final id = c['id'];
      final stamp = c['_stamp'];
      if (id is String && stamp is String && c['_same'] != true) {
        _old[id] = c;
        stamps[id] = stamp;
      }
    }
  }
  final _old = <String, Map<String, dynamic>>{};
  final stamps = <String, String>{};
  Map<String, dynamic>? combine(Map<String, dynamic> delta) {
    final rows = <Map<String, dynamic>>[];
    if (delta['circles'] is! List) return null;
    for (final c in (delta['circles'] as List).cast<Map<String, dynamic>>()) {
      if (c['_same'] != true) {
        rows.add(c);
        continue;
      }
      final previous = _old[c['id']];
      if (previous == null || previous['_stamp'] != c['_stamp']) return null;
      rows.add(previous);
    }
    return {...delta, 'circles': rows};
  }
}
