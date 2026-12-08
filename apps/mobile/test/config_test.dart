import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sufaraa_app/core/config.dart';

const _cached = '{"supabase_url":"https://x","supabase_anon_key":"k","min_app_version":"1.0.0","maintenance":false}';

void main() {
  test('الإعداد المحفوظ يُعاد فوراً دون انتظار الشبكة، ويُحدَّث في الخلفية', () async {
    SharedPreferences.setMockInitialValues({'app_config_v1': _cached});
    final gate = Completer<http.Response>();
    final client = MockClient((_) => gate.future);
    AppConfig? fresh;
    final c = await AppConfig.load(client: client, onFresh: (f) => fresh = f).timeout(const Duration(seconds: 1));
    expect(c.supabaseUrl, 'https://x');
    gate.complete(http.Response(_cached.replaceFirst('1.0.0', '9.0.0'), 200));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(fresh?.minAppVersion, '9.0.0');
    expect((await SharedPreferences.getInstance()).getString('app_config_v1'), contains('9.0.0'));
  });

  test('بلا إعداد محفوظ: ينتظر الخادم', () async {
    SharedPreferences.setMockInitialValues({});
    final c = await AppConfig.load(client: MockClient((_) async => http.Response(_cached, 200)));
    expect(c.anonKey, 'k');
  });

  test('نسخة التطبيق المعروضة هي نسخة pubspec.yaml لا رقم قديم', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final v = RegExp(r'^version:\s*([0-9.]+)', multiLine: true).firstMatch(pubspec)!.group(1);
    expect(appVersion, v);
  });
}
