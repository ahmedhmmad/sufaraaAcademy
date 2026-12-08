import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/program_filter.dart';

// نفس حالات apps/web/lib/program-filter.test.ts (spec/106)
void main() {
  test('null في أي طرف = تحفيظ', () {
    expect(samePrograms(null, null), isTrue);
    expect(samePrograms(null, 'hifz'), isTrue);
    expect(samePrograms('hifz', null), isTrue);
    expect(samePrograms('tajweed_improvement', null), isFalse);
    expect(samePrograms(null, 'tajweed_improvement'), isFalse);
    expect(samePrograms('tajweed_improvement', 'tajweed_improvement'), isTrue);
  });

  test('ofProgram يُبقي أعمال البرنامج الحالي فقط', () {
    final items = [
      {'id': 'a', 'program': null},
      {'id': 'b', 'program': 'hifz'},
      {'id': 'c', 'program': 'tajweed_improvement'},
    ];
    expect(ofProgram(items, 'hifz').map((w) => w['id']), ['a', 'b']);
    expect(ofProgram(items, null).map((w) => w['id']), ['a', 'b']);
    expect(ofProgram(items, 'tajweed_improvement').map((w) => w['id']), ['c']);
  });
}
