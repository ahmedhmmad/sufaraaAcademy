import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/identity.dart';

// نفس حالات apps/web/lib/identity.test.ts (الفجوة 50 §4-ط، وAC-T1).
void main() {
  const d = 'sufraa.org';
  test('يُطبَّع إلى أحرف صغيرة بلا مسافات', () => expect(normalizeUsername('  Ahmad.K23 '), 'ahmad.k23'));
  for (final u in ['ahmad.k23', 'a_b.c4', 'user1234']) {
    test('يقبل $u', () => expect(isValidUsername(u), isTrue));
  }
  test('بريد اصطناعي موحد', () => expect(usernameToLoginEmail('Ahmad.K23', d), 'ahmad.k23@users.sufraa.org'));
  test('بريد', () => expect(resolveLoginEmail(' Staff@Example.org ', d), 'staff@example.org'));
  test('جوال E.164', () => expect(resolveLoginEmail('+201012345678', d), 'tel.201012345678@users.sufraa.org'));
  test('البادئة المحجوزة tel. غير صالحة', () {
    expect(isValidUsername('tel.201012345678'), isFalse);
    expect(resolveLoginEmail('tel.201012345678', d), isNull);
  });
  test('اسم مستخدم', () => expect(resolveLoginEmail('Ahmad.K23', d), 'ahmad.k23@users.sufraa.org'));
  test('رقم هوية بأرقام عربية (D170)', () => expect(resolveLoginEmail('٤٠١٢٣٤٥٦٧', d), '401234567@users.sufraa.org'));
  test('فارغ أو غير صالح', () {
    expect(resolveLoginEmail('   ', d), isNull);
    expect(resolveLoginEmail('a b', d), isNull);
    expect(resolveLoginEmail('abc', d), isNull);
  });
  test('اسم المستخدم من رقم الهوية (D170)', () {
    expect(nationalIdToUsername(' ٤٠١-٢٣٤ ٥٦٧ '), '401234567');
    expect(nationalIdToUsername('AB12345'), 'ab12345');
    expect(nationalIdToUsername('\u200f\u202a401234567\u202c\u200f'), '401234567');
    expect(nationalIdToUsername('12'), isNull);
  });
}
