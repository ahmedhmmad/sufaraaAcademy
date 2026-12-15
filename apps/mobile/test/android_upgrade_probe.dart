// Isolated Android upgrade fixture. Never run against an enrolled device.
// Build in debug mode twice with --dart-define=UPGRADE_PROBE=seed or verify.
// Between them install the two store bundles signed with the same test key.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sufaraa_app/core/device.dart';
import 'package:sufaraa_app/core/local_store.dart';
import 'package:sufaraa_app/core/providers.dart';
import 'package:sufaraa_app/core/sync.dart';
import 'package:sufaraa_app/data/api.dart';
import 'package:sufaraa_app/data/outbox_op.dart';

const _user = '00000000-0000-4000-8000-000000015001';
const _device = '00000000-0000-4000-8000-000000015002';
const _date = '2026-12-15';
const _circle = 'test-circle';
const _student = 'test-student';

class _Session implements Session {
  @override
  String get accessToken => 'fixture';
  @override
  bool get isExpired => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth implements GoTrueClient {
  @override
  User get currentUser => const User(
    id: _user,
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-12-15',
  );
  @override
  Session get currentSession => _Session();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Db implements SupabaseClient {
  @override
  final auth = _Auth();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Api implements TeacherApi {
  final counts = <int>[];
  @override
  Future<Map<String, dynamic>> registerDevice({
    required String platform,
    required String appVersion,
    required String publicKey,
    String? fcmToken,
  }) async => {'device_id': _device};
  @override
  Future<Map<String, dynamic>> heartbeat(
    String deviceId, {
    required String appVersion,
    int pendingOps = 0,
    DateTime? oldestPendingAt,
    String? fcmToken,
  }) async {
    counts.add(pendingOps);
    return {'revoked': false};
  }

  @override
  Future<Map<String, dynamic>> refreshSnapshot(
    String deviceId,
    Map<String, dynamic>? previous,
  ) async => {
    'generated_at': DateTime.now()
        .toUtc()
        .add(const Duration(seconds: 1))
        .toIso8601String(),
    'circles': [],
  };
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void check(bool ok, String what) {
  if (!ok) throw StateError(what);
}

String fingerprint(List<OutboxOp> ops) => jsonEncode([
  for (final o in ops)
    [
      o.opId,
      o.opType,
      o.payload,
      o.createdAt.toIso8601String(),
      o.status,
      o.attempts,
      o.seq,
    ],
]);
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const stage = String.fromEnvironment('UPGRADE_PROBE');
  if (!kDebugMode || !['seed', 'verify'].contains(stage)) return;
  try {
    final store = await LocalStore.open(_user);
    final api = _Api();
    final device = DeviceService(api);
    if (stage == 'seed') {
      check((await store.ops()).isEmpty, 'not a fresh fixture');
      await device.ensureRegistered(_user);
      await store.setMeta(
        'signature',
        await device.signOp(_user, 'probe', 'probe'),
      );
      await store.enqueueAttendance(_circle, _date, [
        {'student_id': _student, 'status': 'present'},
      ]);
      await store.markSending(await store.nextBatch(DateTime.now()));
      final id = LocalStore.newOpId();
      await store.enqueue(
        OutboxOp.workCreate,
        {
          'p_client_op_id': id,
          'p_student': _student,
          'p_circle': _circle,
          'p_work_date': _date,
          'p_kind': 'reading',
          'p_start_idx': 25,
          'p_end_idx': 26,
          'p_quarters': 8,
        },
        circleId: _circle,
        workDate: _date,
        opId: id,
      );
      await store.setMeta('before', fingerprint(await store.ops()));
      check((await store.counts()).queued == 2, 'seed count');
      debugPrint('UPGRADE151 SEED pending=2 attempts=1,0');
    } else {
      final rows = await store.ops();
      check(
        rows.length == 2 && await store.getMeta('before') == fingerprint(rows),
        'queue changed',
      );
      check(
        await store.getMeta('signature') ==
            await device.signOp(_user, 'probe', 'probe'),
        'device key changed',
      );
      debugPrint(
        'UPGRADE151 PRESERVED ids,payloads,attempts,order,signing-key',
      );
      final accepted = {rows.first.opId};
      var posts = 0;
      final scope = ProviderContainer(
        overrides: [
          supabaseProvider.overrideWithValue(_Db()),
          currentUidProvider.overrideWithValue(_user),
          apiProvider.overrideWithValue(api),
          deviceProvider.overrideWithValue(device),
          storeProvider.overrideWith((ref) async => store),
        ],
      );
      final controller = scope.read(syncProvider.notifier);
      await http.runWithClient(
        () async {
          await controller.syncNow(force: true);
          await controller.syncNow(force: true);
        },
        () => MockClient((request) async {
          posts++;
          final sent = jsonDecode(request.body)['ops'] as List;
          check(
            sent.length == 2 &&
                sent[0]['op_id'] == rows.first.opId &&
                sent[1]['op_id'] == rows.last.opId,
            'unexpected batch',
          );
          return http.Response(
            jsonEncode({
              'server_time': DateTime.now().toUtc().toIso8601String(),
              'results': [
                for (final op in sent)
                  {
                    'op_id': op['op_id'],
                    'status': accepted.add(op['op_id'] as String)
                        ? 'applied'
                        : 'duplicate',
                    'original_status': 'applied',
                  },
              ],
            }),
            200,
          );
        }),
      );
      check(accepted.length == 2 && posts == 1, 'duplicate dispatch');
      check(
        rows.every((o) => store.wasApplied(o.opId)) &&
            (await store.ops()).isEmpty,
        'missing receipts',
      );
      check(api.counts.first == 2 && api.counts.last == 0, 'stale count');
      scope.dispose();
      debugPrint(
        'UPGRADE151 VERIFIED accepted=2 batches=1 duplicate_receipt=1 queue=0 counts=${api.counts}',
      );
    }
    await store.close();
  } catch (e, s) {
    debugPrint('UPGRADE151 FAILED $e $s');
  }
}
