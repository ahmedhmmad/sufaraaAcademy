import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../widgets/common.dart';
import '../features/messages/notifications_screen.dart';
import '../features/messages/conversation_screen.dart';
import '../features/messages/messages_screen.dart';
import 'providers.dart';
import 'sync.dart';
import 'mobile_health.dart';
import 'push_channel.dart';

class AndroidPush {
  AndroidPush(this.ref, this.context);

  final WidgetRef ref;
  final BuildContext Function() context;
  bool _disposed = false;
  bool _connecting = false;
  bool _retry = false;
  String? _registeredToken;
  String? _deviceId;

  void start() {
    if (!Platform.isAndroid) return;
    pushChannel.setMethodCallHandler((call) async {
      if (_disposed) return;
      switch (call.method) {
        case 'online':
          await ref.read(syncProvider.notifier).syncNow(quiet:true);
        case 'received':
          refreshNotifications(ref);
          ref.invalidate(unreadMessagesProvider);
          ref.invalidate(conversationsProvider);
        case 'opened':
        case 'tokenChanged':
          await connect();
      }
    });
    unawaited(connect());
  }

  void dispose() {
    _disposed = true;
    if (Platform.isAndroid) pushChannel.setMethodCallHandler(null);
  }

  bool _current(String uid) => !_disposed && ref.read(currentUidProvider) == uid;

  Future<void> connect() async {
    if (!Platform.isAndroid || _disposed) return;
    if (_connecting) {
      _retry = true;
      return;
    }
    final uid = ref.read(currentUidProvider);
    if (uid == null) return;
    _connecting = true;
    try {
      final device = ref.read(deviceProvider);
      final deviceId = await device.ensureRegistered(uid);
      if (!_current(uid)) return;
      await _openPending(uid, deviceId);
      if (!_current(uid)) return;
      final token = await pushChannel.invokeMethod<String>('connect', deviceId);
      if (!_current(uid) || token == null || token.isEmpty) return;
      if (_registeredToken == token && _deviceId == deviceId) return;
      final store = await ref.read(storeProvider.future);
      final counts = await store?.counts();
      if (!_current(uid)) return;
      final revoked = await device.checkIn(uid, fcmToken: token,
          pendingOps: counts?.queued ?? 0, oldestPending: counts?.oldest);
      if (!_current(uid)) return;
      if (revoked) {
        await clearPushDevice();
        return;
      }
      MobileHealth.count('push_ok');
      _registeredToken = token;
      _deviceId = deviceId;
    } catch (_) {
      // Offline or Google Play services unavailable. Retry on resume.
      MobileHealth.count('push_error');
      debugPrint('Android notification registration deferred');
    } finally {
      _connecting = false;
      if (_retry && !_disposed) {
        _retry = false;
        unawaited(connect());
      }
    }
  }

  Future<void> _openPending(String uid, String deviceId) async {
    final id = await pushChannel.invokeMethod<String>('opened', deviceId);
    if (!_current(uid) || id == null || id.isEmpty) return;
    final router = GoRouter.of(context());
    try {
      final item = await ref.read(apiProvider).openNotification(id);
      if (!_current(uid)) return;
      refreshNotifications(ref);
      final destination = notificationDestination(item) ?? '/notifications';
      if (destination.startsWith('/conversation/')) {
        ref.invalidate(conversationProvider(destination.split('/').last));
      }
      if (router.state.uri.path != destination) {
        unawaited(router.push<void>(destination));
      }
    } catch (_) {
      if (_current(uid) && router.state.uri.path != '/notifications') {
        unawaited(router.push<void>('/notifications'));
      }
      if (_current(uid)) showToast(context(), 'تعذّر تسجيل القراءة. اضغط على الإشعار لإعادة المحاولة.', error: true);
    }
  }
}
