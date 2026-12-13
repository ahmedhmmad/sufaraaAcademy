import 'dart:io';

import 'package:flutter/services.dart';

const pushChannel = MethodChannel('academy/push');

Future<void> _invoke(String action, [Object? id]) async {
  if (!Platform.isAndroid) return;
  try {
    await pushChannel.invokeMethod<void>(action, id);
  } on MissingPluginException {
    // Flutter widget tests run without an Android activity.
  } on PlatformException {
    // Notification cleanup must not block signing out or synchronizing the inbox.
  }
}

Future<void> dismissConversationAlerts(List<String> ids) async {
  if (ids.isNotEmpty) await _invoke('dismissConversation', ids);
}

Future<void> clearPushDevice() => _invoke('clear');
Future<void> dismissNotifications([String? id]) => _invoke('dismiss', id);
