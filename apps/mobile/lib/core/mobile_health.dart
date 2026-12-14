import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Only integer durations and fixed counters. Never record exception text, URLs,
// notification payloads, names, IDs of students or the contents of an operation.
class MobileHealth {
  static final boot = Stopwatch();
  static final _data = <String, int>{};
  static bool _sending = false;
  static void install() {
    boot.start();
    final framework = FlutterError.onError;
    FlutterError.onError = (details) {
      count('framework');
      framework?.call(details);
    };
    final previous = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, trace) {
      count('uncaught');
      unawaited(_persistError());
      return previous?.call(error, trace) ?? false;
    };
  }

  static Future<void> _persistError() async {
    try {
      await (await SharedPreferences.getInstance()).setBool(
        'last_unhandled',
        true,
      );
    } catch (_) {}
  }

  static void count(String key, [int amount = 1]) =>
      _data[key] = (_data[key] ?? 0) + amount;
  static void sample(String key, Stopwatch timer) {
    if (!timer.isRunning) return;
    timer.stop();
    count('${key}_ms', timer.elapsedMilliseconds.clamp(0, 120000));
    count('${key}_n');
  }

  static Future<void> flush(SupabaseClient db, String device) async {
    if (_sending) return;
    _sending = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final previous = prefs.getBool('last_unhandled') == true;
      final report = Map.of(_data);
      if (previous && !report.containsKey('uncaught')) report['uncaught'] = 1;
      if (report.isEmpty) return;
      await db
          .rpc(
            'record_mobile_health',
            params: {'p_device': device, 'p_metrics': report},
          )
          .timeout(const Duration(seconds: 8));
      for (final entry in report.entries) {
        final left = (_data[entry.key] ?? 0) - entry.value;
        if (left > 0) {
          _data[entry.key] = left;
        } else {
          _data.remove(entry.key);
        }
      }
      if (previous) await prefs.remove('last_unhandled');
    } catch (_) {
      /* Diagnostics must never block the outbox. */
    } finally {
      _sending = false;
    }
  }
}
