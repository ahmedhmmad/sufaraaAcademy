import 'dart:convert';
import 'dart:io' show Platform;

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../data/api.dart';
import 'config.dart';
import 'queue_report.dart';

/// الرسالة الموقَّعة لكل عملية: كما `signedMessage` في apps/web/lib/server/sync-push.ts.
Future<List<int>> signedMessage(String opId, String userId, String payload) async {
  final hash = await Sha256().hash(utf8.encode(payload));
  final hex = hash.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return utf8.encode('$opId\n$userId\n$hex');
}

/// تسجيل الجهاز ونبضته (D135، 51 §4.7). لكل مستخدم على الجهاز مفتاح Ed25519 خاص به (07 §1)،
/// بذرته في التخزين الآمن (Keychain / Keystore)، والعام يُسجَّل في الخادم. يُستعمل لاحقاً لتوقيع عمليات F2.
class DeviceService {
  DeviceService(this._api, {FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  final TeacherApi _api;
  final reports = QueueReports();
  final FlutterSecureStorage _storage;

  String _seedKey(String userId) => 'device_seed_$userId';
  String _idKey(String userId) => 'device_id_$userId';

  Future<String> _publicKey(String userId) async {
    final algorithm = Ed25519();
    final saved = await _storage.read(key: _seedKey(userId));
    final SimpleKeyPair pair;
    if (saved == null) {
      pair = await algorithm.newKeyPair();
      await _storage.write(key: _seedKey(userId), value: base64Encode(await pair.extractPrivateKeyBytes()));
    } else {
      pair = await algorithm.newKeyPairFromSeed(base64Decode(saved));
    }
    return base64Encode((await pair.extractPublicKey()).bytes);
  }

  /// معرّف الجهاز المسجَّل لهذا المستخدم (يُسجَّل أول مرة عند الاتصال).
  final _registering = <String, Future<String>>{};

  Future<String> ensureRegistered(String userId) => _registering.putIfAbsent(userId, () async {
    try {
      return await _register(userId);
    } finally {
      _registering.remove(userId);
    }
  });

  Future<String> _register(String userId) async {
    final saved = await _storage.read(key: _idKey(userId));
    if (saved != null) return saved;
    final res = await _api.registerDevice(
      platform: Platform.isIOS ? 'ios' : 'android',
      appVersion: appVersion,
      publicKey: await _publicKey(userId),
    );
    final id = res['device_id'] as String;
    await _storage.write(key: _idKey(userId), value: id);
    return id;
  }

  /// بعد الدخول وعند كل مزامنة (كل 15 دقيقة على الأكثر): نبضة بعدد المعلّق وأقدمه (07 §7). يعيد true إن كان الجهاز ملغى.
  Future<bool> checkIn(String userId, {int pendingOps = 0, DateTime? oldestPending, String? fcmToken}) async {
    return reports.send((user: userId, count: pendingOps, oldest: oldestPending), () async {
      final deviceId = await ensureRegistered(userId);
      final beat = await _api.heartbeat(deviceId, appVersion: appVersion, pendingOps: pendingOps, oldestPendingAt: oldestPending, fcmToken: fcmToken);
      return beat['revoked'] == true;
    });
  }

  /// توقيع عملية بمفتاح الجهاز (07 §1): `op_id\nuser_id\nsha256(payload)`، كما يتحقق /api/v1/sync/push.
  Future<String> signOp(String userId, String opId, String payload) async {
    final saved = await _storage.read(key: _seedKey(userId));
    if (saved == null) throw StateError('device key missing');
    final pair = await Ed25519().newKeyPairFromSeed(base64Decode(saved));
    final message = await signedMessage(opId, userId, payload);
    final sig = await Ed25519().sign(message, keyPair: pair);
    return base64Encode(sig.bytes);
  }

  /// عند الخروج: لا تصل إشعارات هذا المستخدم إلى الجهاز بعده.
  Future<void> beforeSignOut(String userId) async {
    final deviceId = await _storage.read(key: _idKey(userId));
    if (deviceId != null) {
      try {
        await _api.unregisterPush(deviceId);
      } catch (_) {
        // الخروج لا ينتظر الشبكة
      }
    }
  }

  /// جهاز ملغى: يُمحى ما يخص المستخدم محلياً (لا عمليات معلقة في F1).
  Future<void> wipe(String userId) async {
    await _storage.delete(key: _seedKey(userId));
    await _storage.delete(key: _idKey(userId));
  }
}
