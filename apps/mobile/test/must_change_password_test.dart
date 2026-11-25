import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/identity.dart';

// ردّ me() يضع العلم داخل profile (D169): القراءة من الجذر كانت تُدخل صاحب الكلمة المؤقتة إلى الرئيسية بلا صلاحية
void main() {
  test('العلم داخل profile', () {
    expect(mustChangePassword({'profile': {'must_change_password': true}}), isTrue);
    expect(mustChangePassword({'profile': {'must_change_password': false}}), isFalse);
  });
  test('العلم في الجذر لا يُعتدّ به، وغياب profile لا يكسر', () {
    expect(mustChangePassword({'must_change_password': true}), isFalse);
    expect(mustChangePassword({'profile': null}), isFalse);
    expect(mustChangePassword(<String, dynamic>{}), isFalse);
  });
}
