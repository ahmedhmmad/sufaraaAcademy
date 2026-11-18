import { describe, expect, it } from 'vitest';
import { letterBodyText, parseLetterBody } from './letters';

describe('نص الكتاب الرسمي (D124)', () => {
  it('الأقسام والبنود والفقرات كما في التعميم المرفق', () => {
    const b = parseLetterBody(`حرصًا من إدارة الأكاديمية على ضبط العمل، تقرر ما يلي:
أولًا: اعتماد وتثبيت أسماء العاملين
- اعتماد كشوف رسمية بأسماء جميع العاملين.
2. تعتبر الكشوف المعتمدة مرجعًا أساسيًا.
## خاتمة

يُعمل بهذا التعميم اعتبارًا من تاريخه.`);
    expect(b.map((x) => x.t)).toEqual(['p', 'h', 'li', 'li', 'h', 'p']);
    expect(b[1]!.x).toBe('أولًا: اعتماد وتثبيت أسماء العاملين');
    expect(b[3]!.x).toBe('تعتبر الكشوف المعتمدة مرجعًا أساسيًا.');
  });
  it('النص يعود كما كُتب للتعديل', () => {
    const text = 'فقرة\nثانيًا: ضوابط\n- بند\n## عنوان';
    expect(letterBodyText(parseLetterBody(text))).toBe(text);
  });
});
