import { describe, expect, it } from 'vitest';
import { letterBodyCss, letterBodyHtml, usedLetterFonts, type LetterBlock, type LetterRun } from './letters';
import { blocksToDoc, docToBlocks, type DocNode } from './letters-doc';
import { LETTER_FONTS, letterFontFaceCss, letterFontFiles } from './letter-fonts';

// D217 (spec/88): أي لون للنص وتظليله بصيغة #rrggbb، والخط من قائمة ثابتة
const BLOCKS: LetterBlock[] = [
  { t: 'p', x: 'أحمر مظلل وخط', r: [{ x: 'أحمر', c: '#c00000' }, { x: ' مظلل', hl: '#fff59d' }, { x: ' وخط', f: 'naskh', c: 'navy' }] },
  { t: 'tbl', rows: [['خلية']], cs: [{ r: 0, c: 0, runs: [{ x: 'خلية', f: 'kufi', hl: '#c8e6c9' }] }] },
];

describe('خطوط وألوان النص (D217)', () => {
  it('الذهاب والإياب عبر المحرّر لا يغيّر الكتل', () => {
    expect(docToBlocks(blocksToDoc(BLOCKS))).toEqual(BLOCKS);
  });

  it('الطباعة: اللون الحر في style، والهوية والخط بأصناف', () => {
    const html = letterBodyHtml(BLOCKS);
    expect(html).toContain('<span style="color:#c00000">أحمر</span>');
    expect(html).toContain('<span style="background:#fff59d"> مظلل</span>');
    expect(html).toContain('<span class="lt-c-navy lt-f-naskh"> وخط</span>');
    expect(html).toContain('<span class="lt-f-kufi" style="background:#c8e6c9">خلية</span>');
  });

  it('لا يصل إلى style إلا #rrggbb (القيمة القادمة من الخادم بلا تحقق في المتصفح)', () => {
    const evil = [{ t: 'p', x: 'س', r: [{ x: 'س', c: 'red;background:url(x)', hl: '#fff"onload="x', f: 'Arial' } as unknown as LetterRun] }] as LetterBlock[];
    expect(letterBodyHtml(evil)).toBe('<p>س</p>');
  });

  it('من المحرّر: rgb() واللون المختصر يصيران #rrggbb، ولون الهوية مفتاحه، والخط غير المعروف يسقط', () => {
    const doc: DocNode = {
      type: 'doc',
      content: [
        {
          type: 'paragraph',
          content: [
            { type: 'text', text: 'أ', marks: [{ type: 'textStyle', attrs: { color: 'rgb(255, 0, 0)', backgroundColor: '#ff0' } }] },
            { type: 'text', text: 'ب', marks: [{ type: 'textStyle', attrs: { color: '#0F2352', fontFamily: "'LT Tajawal'" } }] },
            { type: 'text', text: 'ج', marks: [{ type: 'textStyle', attrs: { fontFamily: 'Arial', backgroundColor: 'rgba(0, 0, 0, 0)' } }] },
          ],
        },
      ],
    };
    expect(docToBlocks(doc)).toEqual([{ t: 'p', x: 'أبج', r: [{ x: 'أ', c: '#ff0000', hl: '#ffff00' }, { x: 'ب', c: 'navy', f: 'tajawal' }, { x: 'ج' }] }]);
  });

  it('الخطوط المستعملة وحدها تُضمَّن في الورقة', () => {
    expect(usedLetterFonts(BLOCKS).sort()).toEqual(['kufi', 'naskh']);
    expect(usedLetterFonts([{ t: 'p', x: 'بلا خط' }])).toEqual([]);
    const css = letterFontFaceCss(['naskh'], (f) => `/x/${f}`);
    expect(css.match(/@font-face/g)).toHaveLength(4);
    expect(css).toContain("font-family: 'LT Naskh'; font-weight: 700");
    expect(css).toContain('src: url(/x/naskh-arabic-400.woff2)');
    expect(letterFontFiles('cairo').map((f) => f.file)).toEqual(['cairo-arabic-400.woff2', 'cairo-arabic-700.woff2', 'cairo-latin-400.woff2', 'cairo-latin-700.woff2']);
  });

  it('أنماط الطباعة تشمل كل الخطوط', () => {
    const css = letterBodyCss({ navy: '#000', gold: '#000', navyLight: '#000', inkMuted: '#000' });
    for (const k of Object.keys(LETTER_FONTS)) expect(css).toContain(`.lt-f-${k} {`);
  });
});
