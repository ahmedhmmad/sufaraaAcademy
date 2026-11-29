import { describe, expect, it } from 'vitest';
import { letterBodyCss, letterBodyHtml, parseLetterBody, type LetterBlock, type LetterRun } from './letters';
import { blocksToDoc, docToBlocks, type DocNode } from './letters-doc';

// التنسيق المتقدم (D202، spec/87): حقول اختيارية على الكتل نفسها
const RICH: LetterBlock[] = [
  { t: 'h', x: 'عنوان رئيسي', lv: 1, align: 'center' },
  { t: 'p', x: 'نص **عريض** ومائل', r: [{ x: 'نص ' }, { x: 'عريض', b: 1 }, { x: ' ومائل', i: 1, z: 16, c: 'gold', hl: 'goldSoft' }], align: 'justify', ind: 2, lh: 1.5 },
  { t: 'li', x: 'بند أول' },
  { t: 'li', x: 'بند فرعي', ind: 1 },
  { t: 'ul', x: 'نقطة أعمق', ind: 2 },
  { t: 'li', x: 'بند ثانٍ' },
  { t: 'hr', x: '' },
  { t: 'pb', x: '' },
  {
    t: 'tbl',
    rows: [['المركز', '', 'العدد'], ['الدرداء', 'أ', '5'], ['', 'ب', '6']],
    m: [[0, 0, 1, 2], [1, 0, 2, 1]],
    cs: [{ r: 1, c: 2, a: 'left', bg: 'goldSoft' }, { r: 2, c: 1, runs: [{ x: 'ب', i: 1, c: 'navy' }] }],
  },
  { t: 'tbl', rows: [['بلا', 'رأس']], hd: 0 },
  { t: 'p', x: 'سطر عادي' },
];

describe('التنسيق المتقدم في نص الكتاب (D202)', () => {
  it('الذهاب والإياب عبر المحرّر لا يغيّر الكتل', () => {
    expect(docToBlocks(blocksToDoc(RICH))).toEqual(RICH);
  });

  it('المستند: مستوى العنوان، والقوائم المتداخلة، والدمج، والرأس', () => {
    const doc = blocksToDoc(RICH);
    expect(doc.content![0]).toMatchObject({ type: 'heading', attrs: { level: 1, textAlign: 'center' } });
    expect(doc.content![1]).toMatchObject({ attrs: { textAlign: 'justify', indent: 2, lineHeight: 1.5 } });
    // بند أول ← داخله قائمة مرقّمة ← داخلها قائمة نقطية
    const ol = doc.content![2]!;
    expect(ol.type).toBe('orderedList');
    expect(ol.content!).toHaveLength(2);
    expect(ol.content![0]!.content![1]).toMatchObject({ type: 'orderedList' });
    expect(ol.content![0]!.content![1]!.content![0]!.content![1]).toMatchObject({ type: 'bulletList' });
    expect(doc.content!.map((n) => n.type).slice(3, 5)).toEqual(['horizontalRule', 'pageBreak']);
    const tbl = doc.content![5]!;
    expect(tbl.content![0]!.content!.map((c) => [c.type, c.attrs?.colspan])).toEqual([['tableHeader', 2], ['tableHeader', undefined]]);
    expect(tbl.content![1]!.content![0]!.attrs).toMatchObject({ rowspan: 2 });
    // الصف الثالث: خليته الأولى مغطاة بالدمج
    expect(tbl.content![2]!.content).toHaveLength(2);
    expect(doc.content![6]!.content![0]!.content![0]!.type).toBe('tableCell');
  });

  it('الطباعة: أصناف ثابتة للحجم واللون والمحاذاة، وقوائم متداخلة، ودمج الخلايا', () => {
    const html = letterBodyHtml(RICH);
    expect(html).toContain('<h3 class="lt-center lt-h1">عنوان رئيسي</h3>');
    expect(html).toContain('<p class="lt-justify lt-ind2 lt-lh15">نص <b>عريض</b><span class="lt-z16 lt-c-gold lt-hl-goldSoft"><i> ومائل</i></span></p>');
    expect(html).toContain('<ol><li>بند أول<ol><li>بند فرعي<ul><li>نقطة أعمق</li></ul></li></ol></li><li>بند ثانٍ</li></ol>');
    expect(html).toContain('<hr class="lt-hr"><div class="lt-pb"></div>');
    expect(html).toContain('<thead><tr><th colspan="2">المركز</th><th>العدد</th></tr></thead>');
    expect(html).toContain('<tr><td rowspan="2">الدرداء</td><td>أ</td><td class="lt-left lt-bg-goldSoft">5</td></tr><tr><td><span class="lt-c-navy"><i>ب</i></span></td><td>6</td></tr>');
    expect(html).toContain('<table class="lt-tbl lt-nohead"><tbody><tr><td>بلا</td><td>رأس</td></tr></tbody></table>');
  });

  it('لا قيمة من خارج القوائم تصل إلى HTML (الكتلة القادمة من الخادم بلا تحقق في المتصفح)', () => {
    const evil = [{ t: 'p', x: 'س', r: [{ x: '<img src=x>', z: 99, c: 'red" onclick="x', hl: 'x' } as unknown as LetterRun], align: 'x" onload="y' as never, lh: 7 }] as LetterBlock[];
    const html = letterBodyHtml(evil);
    expect(html).toBe('<p>&lt;img src=x&gt;</p>');
  });

  it('الكتب القديمة: الشكل المطبوع كما كان بلا أي صنف جديد', () => {
    const old = parseLetterBody('>> **بسم الله**\n## عنوان\n- بند\n• نقطة\n| أ | ب |\n| ج | د |\nفقرة');
    expect(letterBodyHtml(old)).toBe(
      '<p class="lt-center"><b>بسم الله</b></p><h3>عنوان</h3><ol><li>بند</li></ol><ul><li>نقطة</li></ul><table class="lt-tbl"><thead><tr><th>أ</th><th>ب</th></tr></thead><tbody><tr><td>ج</td><td>د</td></tr></tbody></table><p>فقرة</p>',
    );
    expect(docToBlocks(blocksToDoc(old))).toEqual(old);
  });

  it('تنسيق من مستند المحرّر: حجم غير متاح يسقط، واللون الحر يبقى (D218)، والحجم داخل الجدول للملاءمة', () => {
    const doc: DocNode = {
      type: 'doc',
      content: [
        { type: 'paragraph', content: [{ type: 'text', text: 'أحمر', marks: [{ type: 'textStyle', attrs: { color: '#ff0000', fontSize: '15pt' } }] }, { type: 'text', text: ' كحلي', marks: [{ type: 'textStyle', attrs: { color: '#0F2352' } }] }] },
        { type: 'table', content: [{ type: 'tableRow', content: [{ type: 'tableHeader', content: [{ type: 'paragraph', content: [{ type: 'text', text: 'كبير', marks: [{ type: 'textStyle', attrs: { fontSize: '24pt' } }] }] }] }] }] },
      ],
    };
    expect(docToBlocks(doc)).toEqual([
      { t: 'p', x: 'أحمر كحلي', r: [{ x: 'أحمر', c: '#ff0000' }, { x: ' كحلي', c: 'navy' }] },
      { t: 'tbl', rows: [['كبير']] },
    ]);
  });

  it('أنماط الطباعة تشمل كل الأحجام والألوان', () => {
    const css = letterBodyCss({ navy: '#000', gold: '#000', navyLight: '#000', inkMuted: '#000' });
    expect(css).toContain('.lt-z16 { font-size: 16pt; }');
    expect(css).toContain('.lt-c-gold {');
    expect(css).toContain('.lt-pb { break-after: page;');
  });
});
