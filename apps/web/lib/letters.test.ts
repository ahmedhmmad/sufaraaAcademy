import { describe, expect, it } from 'vitest';
import { inlineHtml, LETTER_CONTENT_WIDTH_PX, LETTER_SIG_FIT_JS, LETTER_SIGS_WIDTH_PX, LETTER_TABLE_FIT_JS, letterBodyHtml, letterBodyText, parseLetterBody } from './letters';

describe('نص الكتاب الرسمي (D124)', () => {
  it('الأقسام والبنود والفقرات كما في التعميم المرفق', () => {
    const b = parseLetterBody(`حرصًا من إدارة الأكاديمية على ضبط العمل، تقرر ما يلي:
أولًا: اعتماد وتثبيت أسماء العاملين
- اعتماد كشوف رسمية بأسماء جميع العاملين.
2. تعتبر الكشوف المعتمدة مرجعًا أساسيًا.
## خاتمة

يُعمل بهذا التعميم اعتبارًا من تاريخه.`);
    expect(b.map((x) => x.t)).toEqual(['p', 'h', 'li', 'li', 'h', 'p']);
    expect(b[1]).toMatchObject({ x: 'أولًا: اعتماد وتثبيت أسماء العاملين' });
    expect(b[3]).toMatchObject({ x: 'تعتبر الكشوف المعتمدة مرجعًا أساسيًا.' });
  });
  it('النص يعود كما كُتب للتعديل', () => {
    const text = 'فقرة\nثانيًا: ضوابط\n- بند\n## عنوان';
    expect(letterBodyText(parseLetterBody(text))).toBe(text);
  });
});


describe('تنسيق نص الكتاب والصور (D143)', () => {
  const text = `>> **بسم الله الرحمن الرحيم**
فقرة فيها __تسطير__ و**عريض**.
• بند نقطي
- بند مرقّم
| الاسم | المركز |
| أحمد | الرمال |
[صورة 2]`;

  it('الكتل الجديدة: توسيط، ونقطي، وجدول، وصورة، والعودة إلى النص كما كُتب', () => {
    const b = parseLetterBody(text);
    expect(b.map((x) => x.t)).toEqual(['p', 'p', 'ul', 'li', 'tbl', 'img']);
    expect(b[0]).toMatchObject({ align: 'center' });
    expect(b[4]).toEqual({ t: 'tbl', rows: [['الاسم', 'المركز'], ['أحمد', 'الرمال']] });
    expect(b[5]).toEqual({ t: 'img', n: 2 });
    expect(letterBodyText(b)).toBe(text);
  });

  it('العريض والتسطير بعد تهريب النص، فلا HTML من الكاتب', () => {
    expect(inlineHtml('**عريض** و__مسطّر__')).toBe('<b>عريض</b> و<u>مسطّر</u>');
    expect(inlineHtml('<script>alert(1)</script> **x**')).toBe('&lt;script&gt;alert(1)&lt;/script&gt; <b>x</b>');
  });

  it('الرسم: رأس الجدول، والصورة بمصدرها وتعليقها، والصورة المفقودة تنبيه', () => {
    const html = letterBodyHtml(parseLetterBody(text), new Map([[2, { src: 'data:image/png;base64,AA', width: 'half', caption: 'حفل التكريم' }]]));
    expect(html).toContain('<th>الاسم</th>');
    expect(html).toContain('<ul><li>بند نقطي</li></ul><ol><li>بند مرقّم</li></ol>');
    expect(html).toContain('class="lt-img lt-half"');
    expect(html).toContain('<figcaption>حفل التكريم</figcaption>');
    expect(letterBodyHtml([{ t: 'img', n: 3 }])).toContain('صورة 3 غير مرفوعة');
  });
});

describe('أسماء الموقّعين سطر واحد (طلب المالك 2026-11-30)', () => {
  it('دالة الملاءمة نص JS صالح، وجدول التوقيعات أعرض من المنطقة الآمنة بـ20mm', () => {
    const fit = new Function(`${LETTER_SIG_FIT_JS}; return sufraaFitSigs;`)();
    expect(typeof fit).toBe('function');
    expect(Math.round(LETTER_SIGS_WIDTH_PX - LETTER_CONTENT_WIDTH_PX)).toBe(76);
  });
});

describe('ملاءمة جداول الكتاب لعرض الصفحة (متابعة D199)', () => {
  it('الدالة نص JS صالح يُضمَّن في الورقة، والجدول بلا تصغير ثابت', () => {
    const fit = new Function(`${LETTER_TABLE_FIT_JS}; return sufraaFitTables;`)();
    expect(typeof fit).toBe('function');
    const html = letterBodyHtml(parseLetterBody(`| ${Array.from({ length: 15 }, (_, i) => `ع${i}`).join(' | ')} |\n| ${Array(15).fill('س').join(' | ')} |`));
    expect(html).toContain('<table class="lt-tbl">');
    expect(html).not.toContain('lt-dense');
  });
});
