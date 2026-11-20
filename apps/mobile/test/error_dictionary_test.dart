import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/errors.dart';

// القاموس المشترك (M6): نسخة التطبيق مطابقة لملف الويب، والرسالة بالسبب ثم بالرمز.
void main() {
  final asset = File('assets/error-dictionary.json').readAsStringSync();
  final dict = ErrorDictionary.parse(asset);

  test('الأصل مطابق لملف الويب', () {
    expect(asset, File('../web/lib/error-dictionary.json').readAsStringSync());
  });
  test('رسالة السبب أولاً (رصد الغائب، AC-T2)', () {
    expect(dict.messageFor('invalid_state', reason: 'student_absent_or_excused'), contains('غائب'));
  });
  test('رسالة الرمز عند سبب مجهول', () {
    expect(dict.messageFor('forbidden', reason: 'no_such_reason'), dict.codes['forbidden']);
  });
  test('رمز مجهول يعود لرسالة الخطأ الداخلي', () {
    expect(dict.messageFor('???'), dict.codes['internal']);
  });
}
