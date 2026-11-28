// مخطط محرّر الكتاب المباشر (spec/86): مقيَّد بما تقبله كتل الكتاب فقط (فقرة بتوسيط، عنوان، قائمة مرقّمة ونقطية،
// جدول، صورة برقمها، عريض وتسطير)، فلا يُنتج المحرّر ولا اللصق تنسيقاً لا يطبعه الـPDF ولا يقبله الخادم (letter_body_ok).
// بلا JSX ليُختبر في Vitest؛ عرض الصورة داخل المحرّر في extensions.tsx.
import { Extension, Node } from '@tiptap/react';
import StarterKit from '@tiptap/starter-kit';
import TextAlign from '@tiptap/extension-text-align';
import { Table, TableCell, TableHeader, TableRow } from '@tiptap/extension-table';

/** الصورة برقمها في صور الكتاب (كتلة img) */
export const LetterImageNode = Node.create({
  name: 'letterImage',
  group: 'block',
  atom: true,
  selectable: true,
  draggable: false,
  addAttributes() {
    return { n: { default: 1, parseHTML: (el) => Number(el.getAttribute('data-letter-image')) || 1 } };
  },
  parseHTML() {
    return [{ tag: 'figure[data-letter-image]' }];
  },
  renderHTML({ node }) {
    return ['figure', { 'data-letter-image': String(node.attrs.n) }];
  },
});

/** اختصارات Word: Ctrl+E توسيط، وTab في القائمة لا يُنشئ قائمة متداخلة (البند سطر واحد في الكتاب) */
const LetterKeys = Extension.create({
  name: 'letterKeys',
  priority: 1000,
  addKeyboardShortcuts() {
    const inListOnly = () => this.editor.isActive('listItem') && !this.editor.isActive('table');
    return {
      'Mod-e': () =>
        this.editor.isActive({ textAlign: 'center' }) ? this.editor.commands.unsetTextAlign() : this.editor.commands.setTextAlign('center'),
      Tab: inListOnly,
      'Shift-Tab': inListOnly,
    };
  },
});

export const letterSchemaExtensions = [
  StarterKit.configure({
    blockquote: false,
    code: false,
    codeBlock: false,
    horizontalRule: false,
    italic: false,
    strike: false,
    link: false,
    hardBreak: false,
    // العنوان في الكتاب مستوى واحد؛ 1–3 تُقبل من اللصق (Word) وكلها «عنوان»
    heading: { levels: [1, 2, 3] },
  }),
  TextAlign.configure({ types: ['heading', 'paragraph'], alignments: ['center'], defaultAlignment: null }),
  Table.configure({ resizable: false, HTMLAttributes: { class: 'lt-tbl' } }),
  TableRow,
  // الخلية فقرات فقط (لا قوائم ولا جداول داخلها)، وأول صف رأس الجدول بالترتيب لا بنوع الخلية
  TableHeader.extend({ content: 'paragraph+' }),
  TableCell.extend({ content: 'paragraph+' }),
  LetterImageNode,
  LetterKeys,
];

/**
 * تنظيف ما يُلصق من Word والمتصفح قبل المخطط: قوائم Word (فقرات MsoList بعلامة مخفية) ← قوائم حقيقية،
 * و align="center" ← محاذاة. الألوان والخطوط والأحجام لا مكان لها في المخطط فتسقط وحدها.
 */
export function cleanPastedHtml(html: string): string {
  if (typeof DOMParser === 'undefined') return html;
  const doc = new DOMParser().parseFromString(html, 'text/html');
  doc.body.querySelectorAll<HTMLElement>('[align]').forEach((el) => {
    if (el.getAttribute('align')?.toLowerCase() === 'center') el.style.textAlign = 'center';
  });
  let list: HTMLElement | null = null;
  for (const p of Array.from(doc.body.querySelectorAll<HTMLElement>('p'))) {
    const isItem = /mso-list:\s*l\d/i.test(p.getAttribute('style') ?? '') || /^MsoListParagraph/i.test(p.className);
    if (!isItem) {
      list = null;
      continue;
    }
    const marker = p.querySelector<HTMLElement>('[style*="mso-list:Ignore"], [style*="mso-list: Ignore"]');
    const sign = (marker?.textContent ?? '').replace(/\s| /g, '');
    marker?.remove();
    const tag = /^[0-9٠-٩a-zA-Zأ-ي]+[.)\-]/.test(sign) ? 'OL' : 'UL';
    if (!list || list.tagName !== tag || list.nextElementSibling !== p) {
      list = doc.createElement(tag);
      p.before(list);
    }
    const li = doc.createElement('li');
    const inner = doc.createElement('p');
    inner.append(...Array.from(p.childNodes));
    li.append(inner);
    list.append(li);
    p.remove();
  }
  return doc.body.innerHTML;
}
