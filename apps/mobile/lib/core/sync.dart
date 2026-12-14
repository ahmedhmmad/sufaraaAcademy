import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/outbox_op.dart';
import 'attendance_tap.dart';
import 'config.dart';
import 'mobile_health.dart';
import 'local_store.dart';
import 'save_receipt.dart';
import 'providers.dart';
import 'push_channel.dart';
import 'work_void.dart';

/// حالة المزامنة للعرض (شريط الحالة وشاشة العمليات المعلّقة).
class SyncState {
  const SyncState({
    this.queued = 0,
    this.review = 0,
    this.syncing = false,
    this.offline = false,
    this.lastSyncAt,
    this.snapshotAt,
    this.lastError,
    this.othersPending = 0,
  });

  final int queued;
  final int review;
  final bool syncing;
  final bool offline;
  final DateTime? lastSyncAt;
  final DateTime? snapshotAt;
  final String? lastError;
  final int othersPending;

  SyncState copyWith({
    int? queued,
    int? review,
    bool? syncing,
    bool? offline,
    DateTime? lastSyncAt,
    DateTime? snapshotAt,
    String? lastError,
    bool clearError = false,
    int? othersPending,
  }) =>
      SyncState(
        queued: queued ?? this.queued,
        review: review ?? this.review,
        syncing: syncing ?? this.syncing,
        offline: offline ?? this.offline,
        lastSyncAt: lastSyncAt ?? this.lastSyncAt,
        snapshotAt: snapshotAt ?? this.snapshotAt,
        lastError: clearError ? null : (lastError ?? this.lastError),
        othersPending: othersPending ?? this.othersPending,
      );
}

/// الجهاز أُلغي من الإدارة (07 §6): يُمحى ما يخص المستخدم ويخرج.
class DeviceRevoked implements Exception {}

/// محرك المزامنة (07 §2، spec/53 §2): يرسل الطابور بالترتيب إلى /api/v1/sync/push، ويسجّل نتيجة كل عملية،
/// ثم ينزّل لقطة جديدة (بعد الإرسال، لأن اللقطة تحرّك مرساة النافذة). لا يحذف عملية دون إيصال.
class SyncController extends Notifier<SyncState> {
  Completer<void>? _running;
  DateTime? _lastBeat;
  Timer? _timer;
  Timer? _refresh;
  bool _sendingSubmission = false;
  bool _requireProgress = false;
  void requireProgress() => _requireProgress = true;

  @override
  SyncState build() {
    ref.onDispose(() { _timer?.cancel(); _refresh?.cancel(); });
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => syncNow(quiet: true));
    return const SyncState();
  }

  SupabaseClient get _db => ref.read(supabaseProvider);

  String? _checkedOwner;
  int _otherCount=0;
  Future<void> refreshCounts() async {
    final store = await ref.read(storeProvider.future);
    if (store == null) return;
    if(_checkedOwner!=store.userId){
      _otherCount=await LocalStore.othersPending(store.userId);
      _checkedOwner=store.userId;
    }
    final c = await store.counts();
    final snap = await store.snapshot();
    state = state.copyWith(
      queued: c.queued,
      review: c.review,
      snapshotAt: snap == null ? null : DateTime.parse(snap['generated_at'] as String).toLocal(),
      othersPending: _otherCount,
    );
  }

  /// يرسل ما في الطابور ثم يحدّث اللقطة. لا يرمي: الحالة تحمل النتيجة. [force] يحدّث اللقطة وإن لم يتغير شيء.
  Future<void> syncNow({bool force = false, bool quiet = false}) async {
    if (_running != null) return _running!.future;
    final run = _running = Completer<void>();
    var changed = false;
    try {
      final store = await ref.read(storeProvider.future);
      final uid = _db.auth.currentUser?.id;
      if (store == null || uid == null || store.userId != uid) return;
      final before = await store.counts();
      final device = ref.read(deviceProvider);
      if (quiet && before.queued == 0 && !force && !device.reports.needsUpdate((user:uid,count:0,oldest:null))) {
        final snap = await store.snapshot();
        final age = snap == null ? null : DateTime.now().difference(DateTime.parse(snap['generated_at'] as String));
        if (age != null && age < const Duration(minutes: 10)) return;
      }
      state = state.copyWith(syncing: true);
      final deviceId = await device.ensureRegistered(uid);
      unawaited(MobileHealth.flush(_db,deviceId));

      final now = DateTime.now();
      if (_lastBeat == null || now.difference(_lastBeat!) > const Duration(minutes: 15)) {
        if (await device.checkIn(uid, pendingOps: before.queued, oldestPending: before.oldest)) throw DeviceRevoked();
        _lastBeat = now;
      }

      var allSent = true;
      while (true) {
        var batch = await store.nextBatch(DateTime.now());
        if (batch.isEmpty) {
          allSent = await _nothingBlocking(store);
          break;
        }
        // إلغاء عمل أُنشئ على الجهاز: يُحلّ معرّفه من إنشائه المطبَّق، أو ينتظره، أو يسقط إن لم يُطبَّق
        final creates = await _voidCreates(store, batch);
        final plan = planBatch(batch, creates);
        for (final o in plan.resolved) {
          await store.updatePayload(o.opId, o.payload);
        }
        for (final o in plan.drop) {
          await store.dismiss(o.opId);
          changed = true;
        }
        if (plan.send.isEmpty) {
          if (plan.drop.isNotEmpty) continue;
          allSent = await _nothingBlocking(store); // ينتظر إنشاءً لم يُطبَّق، أو تخطى ما يحتاج انتباهاً
          break;
        }
        batch = plan.send;
        await store.markSending(batch);
        changed = true;
        final sent = await _push(store, uid, deviceId, batch);
        if (!sent) {
          allSent = false;
          break;
        }
      }

      // اللقطة بعد الإرسال فقط (ف-3): تحديثها قبل إرسال المعلّق يضيّق نافذته
      if (allSent && _sendingSubmission && !_requireProgress && await store.snapshot() != null) {
        // Receipts are durable. Coalesce full downloads during consecutive saves.
        _refresh?.cancel();
        _refresh = Timer(const Duration(seconds: 4), () => syncNow(force:true));
      } else if (allSent) {
        _refresh?.cancel();
        final snap = await ref.read(apiProvider).refreshSnapshot(deviceId,await store.snapshot());
        await store.saveSnapshot(snap);
        changed = true;
      }
      // A snapshot is not proof of an empty queue. Include needs_attention,
      // pending retries and any new work added while this sync was running.
      if (_db.auth.currentUser?.id != uid) return;
      final after = await store.counts();
      if (device.reports.needsUpdate((user:uid,count:after.queued,oldest:after.oldest)) ||
          (allSent && after.queued > 0)) {
        if (await device.checkIn(uid,pendingOps:after.queued,oldestPending:after.oldest)) {
          throw DeviceRevoked();
        }
      }
      if(allSent)state = state.copyWith(offline: false, lastSyncAt: DateTime.now(), clearError: true);
    } on DeviceRevoked {
      await _wipeAndSignOut();
    } catch (e) {
      final revoked = e is PostgrestException && e.message == 'device_revoked';
      if (revoked) {
        await _wipeAndSignOut();
      } else {
        MobileHealth.count('sync_error');
        state = state.copyWith(offline: true, lastError: '$e');
      }
    } finally {
      state = state.copyWith(syncing: false);
      try {
        await refreshCounts();
        if (changed) ref.read(dataVersionProvider.notifier).bump();
      } finally {
        _running = null;
        run.complete();
      }
    }
  }

  /// يرسل دفعة. يعيد false إن توقفت الدفعة (شبكة، أو خادم، أو retry_later) فتنتظر مهلتها.
  Future<bool> _push(LocalStore store, String uid, String deviceId, List<OutboxOp> batch) async {
    final device = ref.read(deviceProvider);
    final ops = <Map<String, dynamic>>[];
    for (final o in batch) {
      final payload = jsonEncode(o.payload);
      ops.add({'op_id': o.opId, 'op_type': o.opType, 'payload': payload, 'signature': await device.signOp(uid, o.opId, payload)});
    }
    final session = _db.auth.currentSession;
    if (session == null) throw StateError('no session');
    if (session.isExpired) await _db.auth.refreshSession();
    final http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('$apiBase/api/v1/sync/push'),
            headers: {
              'content-type': 'application/json',
              'authorization': 'Bearer ${_db.auth.currentSession!.accessToken}',
              ...sessionRoleHeaders, // D185 (7)
            },
            body: jsonEncode({'device_id': deviceId, 'ops': ops}),
          )
          .timeout(const Duration(seconds: 30));
    } catch (e) {
      MobileHealth.count('network');
      await store.markRetry(batch, 'network', DateTime.now());
      state = state.copyWith(offline: true, lastError: 'network');
      return false;
    }
    if (res.statusCode != 200) {
      String? code;
      try {
        code = (jsonDecode(res.body) as Map)['code'] as String?;
      } catch (_) {}
      if (code == 'device_revoked') throw DeviceRevoked();
      await store.markRetry(batch, code ?? 'http_${res.statusCode}', DateTime.now());
      state = state.copyWith(lastError: code ?? 'http_${res.statusCode}');
      return false;
    }
    final body = (jsonDecode(res.body) as Map).cast<String, dynamic>();
    final serverTime = DateTime.parse(body['server_time'] as String);
    var stopped = false;
    final retry = <OutboxOp>[];
    final results = <String, Map<String, dynamic>>{
      for (final r in ((body['results'] as List?) ?? const []).whereType<Map<String, dynamic>>())
        if (r['op_id'] is String) r['op_id'] as String: r,
    };
    for (final o in batch) {
      final opId = o.opId;
      final r = results[opId] ?? const <String, dynamic>{};
      final status = syncResultStatus(r);
      switch (status) {
        case 'applied':
          // مراجعة 3: حضور تخطّى الخادم بعض طلابه (لم يُعَد «مسجّلاً») يظهر في المراجعة لا مطبَّقاً بصمت
          final skipped = skippedAttendanceError(o.opType, r);
          if (skipped != null) {
            await store.markResult(opId, 'rejected', {...r, 'error': skipped});
          } else {
            await store.markResult(opId, 'applied', r, appliedAt: serverTime);
          }
        case 'conflict':
        case 'rejected':
        case 'invalid':
          MobileHealth.count(status);
          await store.markResult(opId, status, r);
        default: // retry_later و skipped: تبقى بالترتيب وتنتظر المهلة
          stopped = true;
          retry.add(o);
      }
    }
    if (retry.isNotEmpty) await store.markRetry(retry, 'retry_later', DateTime.now());
    return !stopped;
  }

  /// عمليات الإنشاء التي تشير إليها إلغاءات أو تعديلات لم يُحلّ معرّفها.
  Future<Map<String, OutboxOp>> _voidCreates(LocalStore store, List<OutboxOp> ops) async {
    final creates = <String, OutboxOp>{};
    for (final o in ops) {
      for (final wop in workRefOps(o)) {
        if (creates.containsKey(wop)) continue;
        final c = await store.op(wop);
        if (c != null) creates[wop] = c;
      }
    }
    return creates;
  }

  /// لا معلّق إلا إلغاءات متخطاة: تُنزَّل اللقطة.
  Future<bool> _nothingBlocking(LocalStore store) async {
    final pending = await store.ops(statuses: ['pending']);
    return onlySkippedVoids(pending, await _voidCreates(store, pending));
  }

  Future<void> _wipeAndSignOut() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return;
    final store = await ref.read(storeProvider.future);
    await store?.close();
    await LocalStore.destroy(uid);
    await ref.read(deviceProvider).wipe(uid);
    await clearPushDevice();
    await ref.read(supabaseProvider).auth.signOut();
  }

  /// A sync already fetching its snapshot may have missed this submission.
  Future<void> syncSubmission() async {
    ref.read(dataVersionProvider.notifier).bump();
    final uid = ref.read(currentUidProvider);
    while (_running != null) { await _running!.future; }
    if (!ref.mounted || uid != ref.read(currentUidProvider)) return;
    _sendingSubmission = true;
    try {
      await syncNow();
    } finally {
      _sendingSubmission = false;
      _requireProgress = false;
    }
  }

  /// بعد كل حفظ: ترسل فوراً إن وُجد اتصال، والعرض يتحدث في الحالتين.
  Future<void> afterLocalChange() async {
    ref.read(dataVersionProvider.notifier).bump();
    await refreshCounts();
    unawaited(syncNow());
  }
}

final syncProvider = NotifierProvider<SyncController, SyncState>(SyncController.new);
