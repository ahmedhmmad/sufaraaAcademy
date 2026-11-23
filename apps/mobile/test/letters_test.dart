// أمثلة apps/web/lib/letters.test.ts نفسها (D124، D143)
import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/letters.dart';

void main() {
  test('الأقسام والبنود والفقرات كما في التعميم المرفق', () {
    final b = parseLetterBody('''حرصًا من إدارة الأكاديمية على ضبط العمل، تقرر ما يلي:
أولًا: اعتماد وتثبيت أسماء العاملين
- اعتماد كشوف رسمية بأسماء جميع العاملين.
2. تعتبر الكشوف المعتمدة مرجعًا أساسيًا.
## خاتمة

يُعمل بهذا التعميم اعتبارًا من تاريخه.''');
    expect(b.map((x) => x['t']).toList(), ['p', 'h', 'li', 'li', 'h', 'p']);
    expect(b[1]['x'], 'أولًا: اعتماد وتثبيت أسماء العاملين');
    expect(b[3]['x'], 'تعتبر الكشوف المعتمدة مرجعًا أساسيًا.');
  });

  test('النص يعود كما كُتب للتعديل', () {
    const text = 'فقرة\nثانيًا: ضوابط\n- بند\n## عنوان';
    expect(letterBodyText(parseLetterBody(text)), text);
  });

  test('الكتل الجديدة: توسيط، ونقطي، وجدول، وصورة، والعودة إلى النص كما كُتب', () {
    const text = '''>> **بسم الله الرحمن الرحيم**
فقرة فيها __تسطير__ و**عريض**.
• بند نقطي
- بند مرقّم
| الاسم | المركز |
| أحمد | الرمال |
[صورة 2]''';
    final b = parseLetterBody(text);
    expect(b.map((x) => x['t']).toList(), ['p', 'p', 'ul', 'li', 'tbl', 'img']);
    expect(b[0]['align'], 'center');
    expect(b[4]['rows'], [['الاسم', 'المركز'], ['أحمد', 'الرمال']]);
    expect(b[5]['n'], 2);
    expect(letterBodyText(b), text);
  });
}
