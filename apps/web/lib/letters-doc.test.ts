import { describe, expect, it } from 'vitest';
import { LETTER_LIMITS, letterBodyHtml, parseLetterBody, type LetterBlock } from './letters';
import { blocksToDoc, docToBlocks, inlineToRuns, usedImageNumbers, type DocNode } from './letters-doc';

const SAMPLE = `>> **بسم الله الرحمن الرحيم**
حرصًا من إدارة الأكاديمية على **ضبط العمل** و__متابعته__، تقرر ما يلي:
أولًا: اعتماد وتثبيت أسماء العاملين
- اعتماد كشوف رسمية بأسماء **__جميع__** العاملين.
2. تعتبر الكشوف المعتمدة مرجعًا أساسيًا.
• بند نقطي
• بند نقطي ثانٍ
## خاتمة
[صورة 2]
| الاسم | المركز | الراتب |
| أحمد محمد | **الدرداء** | 500 |
| سعيد | النور | 400 |

| جدول ثانٍ |
| خلية |
يُعمل بهذا التعميم اعتبارًا من تاريخه.`;

const images = new Map([[2, { src: '/img/2', width: 'half' as const, caption: 'تعليق' }]]);

describe('المحرّر المباشر: الكتل ↔ مستند المحرّر (spec/86)', () => {
  it('العلامات داخل السطر ← تنسيق، بالتداخل', () => {
    expect(inlineToRuns('أ **ب** __ج__ د')).toEqual([
      { text: 'أ ', marks: [] },
      { text: 'ب', marks: ['bold'] },
      { text: ' ', marks: [] },
      { text: 'ج', marks: ['underline'] },
      { text: ' د', marks: [] },
    ]);
    expect(inlineToRuns('**__س__**')).toEqual([{ text: 'س', marks: ['bold', 'underline'] }]);
    expect(inlineToRuns('__**س**__')).toEqual([{ text: 'س', marks: ['underline', 'bold'] }]);
  });

  it('كتاب قائم يُفتح ويُحفظ دون تعديل فلا تتغير كتله ولا شكله المطبوع', () => {
    const blocks = parseLetterBody(SAMPLE);
    const back = docToBlocks(blocksToDoc(blocks));
    expect(back).toEqual(blocks);
    expect(letterBodyHtml(back, images)).toBe(letterBodyHtml(blocks, images));
  });

  it('مستند المحرّر بأنواعه', () => {
    const doc = blocksToDoc(parseLetterBody(SAMPLE));
    expect(doc.content!.map((n) => n.type)).toEqual([
      'paragraph', 'paragraph', 'heading', 'orderedList', 'bulletList', 'heading', 'letterImage', 'table', 'table', 'paragraph',
    ]);
    expect(doc.content![0]).toMatchObject({ attrs: { textAlign: 'center' }, content: [{ text: 'بسم الله الرحمن الرحيم', marks: [{ type: 'bold' }] }] });
    expect(doc.content![3]!.content).toHaveLength(2);
    expect(doc.content![6]).toEqual({ type: 'letterImage', attrs: { n: 2 } });
  });

  it('الجدول غير المتساوي الصفوف يُكمَّل بخلايا فارغة ويُطبع كما هو', () => {
    const blocks: LetterBlock[] = [{ t: 'tbl', rows: [['أ', 'ب', 'ج'], ['د']] }];
    const back = docToBlocks(blocksToDoc(blocks));
    expect(back).toEqual([{ t: 'tbl', rows: [['أ', 'ب', 'ج'], ['د', '', '']] }]);
    expect(letterBodyHtml(back)).toBe(letterBodyHtml(blocks));
  });

  it('ما يكتبه الكاتب: الفقرات الفارغة تُسقط، وتنسيقات متجاورة تُدمج، والمسافات خارج العلامات', () => {
    const doc: DocNode = {
      type: 'doc',
      content: [
        { type: 'paragraph' },
        { type: 'paragraph', content: [{ type: 'text', text: 'نص ' }, { type: 'text', text: 'عريض ', marks: [{ type: 'bold' }] }, { type: 'text', text: 'متصل', marks: [{ type: 'bold' }] }] },
        { type: 'heading', attrs: { level: 3, textAlign: 'center' }, content: [{ type: 'text', text: 'عنوان' }] },
        { type: 'paragraph', attrs: { textAlign: 'start' }, content: [{ type: 'text', text: '- ليست بنداً' }] },
      ],
    };
    expect(docToBlocks(doc)).toEqual([
      { t: 'p', x: 'نص **عريض متصل**' },
      { t: 'h', x: 'عنوان', align: 'center' },
      { t: 'p', x: '- ليست بنداً' },
    ]);
  });

  it('اللصق: القائمة المتداخلة بمستواها، والخلية المدموجة دمجٌ، والجدول الفارغ لا يُحفظ', () => {
    const cell = (text: string, colspan?: number): DocNode => ({ type: 'tableCell', ...(colspan ? { attrs: { colspan } } : {}), content: [{ type: 'paragraph', ...(text ? { content: [{ type: 'text', text }] } : {}) }] });
    const doc: DocNode = {
      type: 'doc',
      content: [
        {
          type: 'bulletList',
          content: [{ type: 'listItem', content: [{ type: 'paragraph', content: [{ type: 'text', text: 'أب' }] }, { type: 'orderedList', content: [{ type: 'listItem', content: [{ type: 'paragraph', content: [{ type: 'text', text: 'ابن' }] }] }] }] }],
        },
        { type: 'table', content: [{ type: 'tableRow', content: [cell('دمج', 2), cell('ج')] }, { type: 'tableRow', content: [cell('1'), cell('2'), cell('3')] }] },
        { type: 'table', content: [{ type: 'tableRow', content: [cell(''), cell('')] }] },
      ],
    };
    expect(docToBlocks(doc)).toEqual([
      { t: 'ul', x: 'أب' },
      { t: 'li', x: 'ابن', ind: 1 },
      { t: 'tbl', rows: [['دمج', '', 'ج'], ['1', '2', '3']], m: [[0, 0, 1, 2]], hd: 0 },
    ]);
  });

  it('الحدود: الجدول 15 عموداً والخلية 500 حرف', () => {
    const wide: DocNode = { type: 'doc', content: [{ type: 'table', content: [{ type: 'tableRow', content: Array.from({ length: 20 }, () => ({ type: 'tableCell', content: [{ type: 'paragraph', content: [{ type: 'text', text: 'س'.repeat(600) }] }] })) }] }] };
    const [t] = docToBlocks(wide);
    expect(t).toMatchObject({ t: 'tbl' });
    const rows = (t as { rows: string[][] }).rows;
    expect(rows[0]).toHaveLength(LETTER_LIMITS.cols);
    expect(rows[0]![0]).toHaveLength(LETTER_LIMITS.cell);
  });

  it('المستند الفارغ: فقرة واحدة للكتابة، ولا كتل', () => {
    expect(blocksToDoc([])).toEqual({ type: 'doc', content: [{ type: 'paragraph' }] });
    expect(docToBlocks(blocksToDoc([]))).toEqual([]);
  });

  it('أرقام الصور المستعملة', () => {
    expect([...usedImageNumbers(parseLetterBody('[صورة 1]\nنص\n[صورة 3]'))]).toEqual([1, 3]);
  });
});
