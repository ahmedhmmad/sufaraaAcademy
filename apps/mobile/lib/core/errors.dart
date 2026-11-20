import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:supabase_flutter/supabase_flutter.dart';

/// قاموس الأخطاء المشترك (M6): `assets/error-dictionary.json` نسخة من `apps/web/lib/error-dictionary.json`،
/// و test/error_dictionary_test.dart يفشل إن اختلفتا. المفتاح `code` أو `code|reason`.
class ErrorDictionary {
  ErrorDictionary({this.codes = const {}, this.reasons = const {}, this.permissions = const {}});

  /// رمز الخطأ ← رسالته (codes.*.message)
  final Map<String, String> codes;

  /// details.reason ← رسالة أدق
  final Map<String, String> reasons;

  /// details.permission ← وصف الصلاحية الناقصة
  final Map<String, String> permissions;

  static ErrorDictionary? _instance;
  static ErrorDictionary get instance => _instance ?? ErrorDictionary();

  static Future<void> load() async {
    _instance = parse(await rootBundle.loadString('assets/error-dictionary.json'));
  }

  static ErrorDictionary parse(String json) {
    final data = jsonDecode(json) as Map<String, dynamic>;
    Map<String, String> strings(Object? m) => {
          if (m is Map<String, dynamic>)
            for (final e in m.entries)
              if (e.value is String) e.key: e.value as String,
        };
    return ErrorDictionary(
      codes: {
        for (final e in (data['codes'] as Map<String, dynamic>).entries) e.key: (e.value as Map)['message'] as String,
      },
      reasons: strings(data['reasons']),
      permissions: strings(data['permissions']),
    );
  }

  /// الرسالة العربية: السبب أولاً، ثم الصلاحية الناقصة، ثم رسالة الرمز (كما في الويب).
  String messageFor(String code, {String? reason, String? permission}) {
    if (reason != null && reasons[reason] != null) return reasons[reason]!;
    if (permission != null && permissions[permission] != null) return permissions[permission]!;
    return codes[code] ?? codes['internal'] ?? 'حدث خطأ غير متوقع';
  }
}

/// خطأ محلي برسالة عربية جاهزة (لا لقطة بعد، حلقة لم تعد له…).
abstract class LocalMessage implements Exception {}

/// خطأ موحَّد من الخادم `{code, message, details}`.
class ApiError implements Exception {
  ApiError(this.code, {this.reason, this.details, this.text});

  final String code;
  final String? reason;
  final Map<String, dynamic>? details;
  final String? text;

  String get message {
    if (text != null) return text!;
    if (code == 'network') return 'لا اتصال بالإنترنت، حاول مرة أخرى';
    if (code == 'invalid_credentials') return 'اسم المستخدم أو كلمة المرور غير صحيحة';
    return ErrorDictionary.instance
        .messageFor(code, reason: reason, permission: details?['permission'] as String?);
  }

  /// كما mapPgError في apps/web/lib/errors.ts: أخطاؤنا ترفع P0001 ورسالتها رمز الخطأ، والتفاصيل JSON.
  factory ApiError.from(Object e) {
    if (e is ApiError) return e;
    if (e is LocalMessage) return ApiError('local', text: e.toString());
    if (e is PostgrestException) {
      if (e.code == 'P0001' && ErrorDictionary.instance.codes.containsKey(e.message)) {
        Map<String, dynamic>? details;
        final raw = e.details;
        if (raw is String) {
          try {
            details = jsonDecode(raw) as Map<String, dynamic>;
          } catch (_) {}
        } else if (raw is Map<String, dynamic>) {
          details = raw;
        }
        return ApiError(e.message, reason: details?['reason'] as String?, details: details);
      }
      if (e.code == '42501') return ApiError('forbidden');
      if (e.code == 'PGRST301' || e.code == '401') return ApiError('unauthenticated');
      return ApiError('internal');
    }
    if (e is AuthException) {
      return ApiError(e.statusCode == '400' ? 'invalid_credentials' : 'unauthenticated');
    }
    return ApiError('network');
  }

  @override
  String toString() => 'ApiError($code${reason == null ? '' : '|$reason'})';
}
