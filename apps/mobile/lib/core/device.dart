import 'dart:convert';
import 'dart:io' show Platform;

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../data/api.dart';
import 'config.dart';

/// تسجيل الجهاز ونبضته (D135، 51 §4.7). لكل مستخدم على الجهاز مفتاح Ed25519 خاص به (07 §1)،
/// بذرته في التخزين الآمن (Keychain / Keystore)، والعام يُسجَّل في الخادم. يُستعمل لاحقاً لتوقيع عمليات F2.
class DeviceService {
  DeviceService(this._api, {FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  final TeacherApi _api;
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

  /// بعد الدخول وعند كل فتح: يسجّل الجهاز إن لزم ثم يرسل نبضة. يعيد true إن كان الجهاز ملغى.
  Future<bool> checkIn(String userId) async {
    var deviceId = await _storage.read(key: _idKey(userId));
    if (deviceId == null) {
      final res = await _api.registerDevice(
        platform: Platform.isIOS ? 'ios' : 'android',
        appVersion: appVersion,
        publicKey: await _publicKey(userId),
      );
      deviceId = res['device_id'] as String;
      await _storage.write(key: _idKey(userId), value: deviceId);
    }
    final beat = await _api.heartbeat(deviceId, appVersion: appVersion);
    return beat['revoked'] == true;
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
