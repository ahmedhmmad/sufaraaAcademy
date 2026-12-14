typedef QueueReport = ({String user, int count, DateTime? oldest});

/// Serialize push-token and sync heartbeats. An old count must never arrive
/// after a newer one. A failed report is retried without replaying any work.
class QueueReports {
  Future<void> _tail = Future.value();
  QueueReport? _reported;
  int _sending = 0;

  bool needsUpdate(QueueReport current) => _sending > 0 || current != _reported;

  Future<bool> send(QueueReport report, Future<bool> Function() heartbeat) {
    _sending++;
    final attempt = _tail
        .then((_) async {
          _reported = null;
          final revoked = await heartbeat();
          if (!revoked) _reported = report;
          return revoked;
        })
        .whenComplete(() {
          _sending--;
        });
    _tail = attempt.then<void>((_) {}, onError: (_) {});
    return attempt;
  }
}
