import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// عنوان الويب (Admin API و /config). يُغيَّر للتطوير المحلي:
/// `flutter run --dart-define=API_BASE=http://10.0.2.2:3000 --dart-define=ACADEMY_DOMAIN=...`
const apiBase = String.fromEnvironment('API_BASE', defaultValue: 'https://app.sufaraaalquran.com');

/// نطاق البريد الاصطناعي لأسماء المستخدمين: يطابق NEXT_PUBLIC_ACADEMY_DOMAIN في الويب (deploy/provision.sh).
/// هو `academy.local` عمداً: معرّف داخلي لأسماء الدخول لا نطاق الموقع، وتغييره يكسر الدخول (deploy/README.md).
const academyDomain = String.fromEnvironment('ACADEMY_DOMAIN', defaultValue: 'academy.local');

/// التطبيق للمعلم فقط الآن (D167 (2)، D185 (7)): كل طلب للخادم يحمل دور الجلسة، فلا يرى من له دور آخر
/// (مشرف، مدير...) إلا ما يراه بصفته معلماً. يرسله عميل Supabase ومسارات الويب (المزامنة والملفات).
const sessionRoleHeaders = {'x-sufraa-role': 'teacher'};

/// نسخة التطبيق للعرض في «حسابي» وللمقارنة مع min_app_version. كانت ثابتة على 1.3.1 منذ إصدارها فلم تتبع pubspec.
/// test/config_test.dart يفشل إن اختلفت عن `version:` في pubspec.yaml، ويمكن تمريرها عند البناء:
/// `flutter build --dart-define=APP_VERSION=x.y.z`.
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '1.4.10');

/// إعداد العميل من GET /api/v1/config (D1): التطبيق لا يضمّن عنوان Supabase، ويحفظ آخر قيمة.
class AppConfig {
  AppConfig({required this.supabaseUrl, required this.anonKey, required this.minAppVersion, required this.maintenance});

  final String supabaseUrl;
  final String anonKey;
  final String minAppVersion;
  final bool maintenance;

  bool get updateRequired => compareVersions(appVersion, minAppVersion) < 0;

  static const _cacheKey = 'app_config_v1';

  factory AppConfig.fromJson(Map<String, dynamic> j) => AppConfig(
        supabaseUrl: j['supabase_url'] as String,
        anonKey: j['supabase_anon_key'] as String,
        minAppVersion: (j['min_app_version'] as String?) ?? '0.0.0',
        maintenance: j['maintenance'] == true,
      );

  /// آخر إعداد محفوظ يُعاد فوراً، ويُحدَّث من الخادم في الخلفية ([onFresh] بالجديد):
  /// كان التطبيق ينتظر الشبكة (حتى 10 ثوانٍ) قبل أن يظهر شيء في كل فتح.
  /// بلا محفوظ: ينتظر الخادم. يرمي إن لم يوجد أيهما.
  static Future<AppConfig> load({http.Client? client, void Function(AppConfig fresh)? onFresh}) async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_cacheKey);
    if (cached != null) {
      final c = AppConfig.fromJson(jsonDecode(cached) as Map<String, dynamic>);
      unawaited(_fetch(prefs, client).then((f) {
        if (f != null) onFresh?.call(f);
      }));
      return c;
    }
    final f = await _fetch(prefs, client);
    if (f == null) throw const ConfigUnavailable();
    return f;
  }

  static Future<AppConfig?> _fetch(SharedPreferences prefs, http.Client? client) async {
    try {
      final res = await (client ?? http.Client())
          .get(Uri.parse('$apiBase/api/v1/config'))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        await prefs.setString(_cacheKey, res.body);
        return AppConfig.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
      }
    } catch (_) {
      // نكمل بالمحفوظ
    }
    final cached = prefs.getString(_cacheKey);
    return cached == null ? null : AppConfig.fromJson(jsonDecode(cached) as Map<String, dynamic>);
  }
}

class ConfigUnavailable implements Exception {
  const ConfigUnavailable();
}

/// مقارنة إصدارين بصيغة x.y.z: سالب إن كان a أقدم.
int compareVersions(String a, String b) {
  List<int> parts(String v) => v.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  final pa = parts(a);
  final pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}
