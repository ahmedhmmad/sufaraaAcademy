import { describe, expect, it } from 'vitest';
import { getSchema } from '@tiptap/react';
import { parseLetterBody } from '@/lib/letters';
import { blocksToDoc, docToBlocks, type DocNode } from '@/lib/letters-doc';
import { letterSchemaExtensions as letterExtensions } from './schema';

// مستند المحرّر المولَّد من كتل الكتاب صالح لمخطط المحرّر الفعلي (spec/86)، فيفتح أي كتاب قائم بلا خطأ
describe('مخطط محرّر الكتاب', () => {
  const schema = getSchema(letterExtensions);
  it('كتاب بكل الأنواع يُفتح في المخطط ويعود كما هو', () => {
    const blocks = parseLetterBody('>> **بسم الله**\nأولًا: عنوان\n- بند\n• نقطة\n[صورة 1]\n| أ | ب |\n| ج |\nفقرة __مسطّرة__');
    const node = schema.nodeFromJSON(blocksToDoc(blocks));
    node.check();
    expect(docToBlocks(node.toJSON() as DocNode)).toEqual(docToBlocks(blocksToDoc(blocks)));
  });
  it('لا تنسيقات خارج ما يقبله الكتاب', () => {
    expect(Object.keys(schema.marks).sort()).toEqual(['bold', 'italic', 'strike', 'textStyle', 'underline']);
    expect(Object.keys(schema.nodes)).not.toContain('codeBlock');
    expect(Object.keys(schema.nodes)).not.toContain('blockquote');
    expect(Object.keys(schema.nodes)).not.toContain('hardBreak');
    expect(Object.keys(schema.nodes)).toEqual(expect.arrayContaining(['pageBreak', 'horizontalRule', 'letterImage', 'table']));
  });
});
