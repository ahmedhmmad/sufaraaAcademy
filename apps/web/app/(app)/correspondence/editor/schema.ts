// مخطط محرّر الكتاب المباشر (spec/86، والتنسيق المتقدم D202 spec/87): مقيَّد بما تقبله كتل الكتاب فقط، فلا يُنتج المحرّر ولا اللصق
// تنسيقاً لا يطبعه الـPDF ولا يقبله الخادم (letter_body_ok): فقرة وعنوان بثلاثة مستويات، ومحاذاة وإزاحة وتباعد أسطر، وقوائم متداخلة،
// وجدول بدمج الخلايا ومحاذاتها وتظليلها، وصورة برقمها، وخط فاصل وفاصل صفحة، وعريض وتسطير ومائل وشطب، وحجم ولون وتظليل من قوائم ثابتة.
// بلا JSX ليُختبر في Vitest؛ عرض الصورة داخل المحرّر في extensions.tsx.
import { Extension, Node } from '@tiptap/react';
import StarterKit from '@tiptap/starter-kit';
import TextAlign from '@tiptap/extension-text-align';
import { BackgroundColor, Color, FontFamily, FontSize, TextStyle } from '@tiptap/extension-text-style';
import { LETTER_FONTS } from '@/lib/letter-fonts';
import { Table, TableCell, TableHeader, TableRow } from '@tiptap/extension-table';
import { Plugin } from '@tiptap/pm/state';
import { CellSelection } from '@tiptap/pm/tables';
import type { ResolvedPos } from '@tiptap/pm/model';
import { LETTER_CELL_BG, LETTER_LINE_HEIGHTS, LETTER_MAX_INDENT, LETTER_SIZES } from '@/lib/letters';

/** بداية الجدول الذي فيه الموضع (أو null) */
function tableStart($pos: ResolvedPos): number | null {
  for (let d = $pos.depth; d > 0; d--) if ($pos.node(d).type.name === 'table') return $pos.before(d);
  return null;
}

/**
 * إبقاء تحديد الخلايا (لدمجها أو تظليلها): بعد تحديد خلايا بالسحب أو Shift+الأسهم يرسل Chrome حدث selectionchange بتحديد
 * يقتطع نص خلية واحدة، فيقرؤه ProseMirror تحديداً نصياً ويضيع تحديد الخلايا (يحدث مع Tiptap 3.33 وprosemirror-tables 1.8.5 دون أي إضافة،
 * جُرِّب في Chrome ظاهراً وخفياً). التحديد القادم من الصفحة يُتجاهل ما دام غير منطوٍ وطرفاه في الجدول نفسه؛ والنقر (مؤشر منطوٍ)
 * والأسهم (يعالجها prosemirror-tables قبل الصفحة) والكتابة تعمل كالمعتاد.
 */
const KeepCellSelection = Extension.create({
  name: 'keepCellSelection',
  addProseMirrorPlugins() {
    return [
      new Plugin({
        props: {
          createSelectionBetween(view, $anchor, $head) {
            const sel = view.state.selection;
            if (!(sel instanceof CellSelection) || $anchor.pos === $head.pos) return null;
            const t = tableStart(sel.$anchorCell);
            return t !== null && tableStart($anchor) === t && tableStart($head) === t ? sel : null;
          },
        },
      }),
    ];
  },
});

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

/** فاصل صفحة (كتلة pb): ما بعده يبدأ في صفحة جديدة من الـPDF */
export const PageBreakNode = Node.create({
  name: 'pageBreak',
  group: 'block',
  atom: true,
  selectable: true,
  parseHTML() {
    return [{ tag: 'div[data-page-break]' }];
  },
  renderHTML() {
    return ['div', { 'data-page-break': '', class: 'lt-pb-editor', contenteditable: 'false' }, 'فاصل صفحة'];
  },
});

declare module '@tiptap/core' {
  interface Commands<ReturnType> {
    letterBlock: {
      indent: () => ReturnType;
      outdent: () => ReturnType;
      setBlockLineHeight: (lh: number | null) => ReturnType;
    };
  }
}

const lhClass = (v: number) => `lt-lh${String(v).replace('.', '')}`;

/** إزاحة الفقرة والعنوان (ind) وتباعد أسطرهما (lh) */
const LetterBlockStyle = Extension.create({
  name: 'letterBlockStyle',
  addGlobalAttributes() {
    return [
      {
        types: ['paragraph', 'heading'],
        attributes: {
          indent: {
            default: 0,
            parseHTML: (el) => Math.min(Number(el.getAttribute('data-indent')) || 0, LETTER_MAX_INDENT),
            renderHTML: (a) => (a.indent ? { 'data-indent': a.indent, class: `lt-ind${a.indent}` } : {}),
          },
          lineHeight: {
            default: null,
            parseHTML: (el) => {
              const v = Number(el.getAttribute('data-lh'));
              return (LETTER_LINE_HEIGHTS as readonly number[]).includes(v) ? v : null;
            },
            renderHTML: (a) => (a.lineHeight ? { 'data-lh': a.lineHeight, class: lhClass(a.lineHeight as number) } : {}),
          },
        },
      },
    ];
  },
  addCommands() {
    const shift =
      (d: number) =>
      () =>
      ({ tr, state, dispatch }: { tr: import('@tiptap/pm/state').Transaction; state: import('@tiptap/pm/state').EditorState; dispatch?: unknown }) => {
        let changed = false;
        state.doc.nodesBetween(state.selection.from, state.selection.to, (node, pos) => {
          if (node.type.name !== 'paragraph' && node.type.name !== 'heading') return;
          // فقرات القوائم والجداول لا تُزاح (القائمة تُزاح بمستواها)
          const $p = state.doc.resolve(pos);
          for (let k = $p.depth; k > 0; k--) if (['listItem', 'tableCell', 'tableHeader'].includes($p.node(k).type.name)) return;
          const next = Math.max(0, Math.min(LETTER_MAX_INDENT, (Number(node.attrs.indent) || 0) + d));
          if (next !== node.attrs.indent) {
            tr.setNodeMarkup(pos, undefined, { ...node.attrs, indent: next });
            changed = true;
          }
        });
        if (changed && dispatch) (dispatch as (t: typeof tr) => void)(tr);
        return changed;
      };
    return {
      indent: shift(1),
      outdent: shift(-1),
      setBlockLineHeight:
        (lh) =>
        ({ commands }) => {
          // الفقرات والعناوين في التحديد معاً (الأمر الأول لا يمنع الثاني)
          const p = commands.updateAttributes('paragraph', { lineHeight: lh });
          const h = commands.updateAttributes('heading', { lineHeight: lh });
          return p || h;
        },
    };
  },
});

/** محاذاة الخلية وتظليلها (cs في كتلة الجدول) */
const cellAttrs = {
  align: {
    default: null,
    parseHTML: (el: HTMLElement) => (['right', 'center', 'left'].includes(el.getAttribute('data-align') ?? '') ? el.getAttribute('data-align') : null),
    renderHTML: (a: Record<string, unknown>) => (a.align ? { 'data-align': a.align, class: `lt-${a.align}` } : {}),
  },
  bg: {
    default: null,
    parseHTML: (el: HTMLElement) => Object.hasOwn(LETTER_CELL_BG, el.getAttribute('data-bg') ?? '') ? el.getAttribute('data-bg') : null,
    renderHTML: (a: Record<string, unknown>) => (a.bg ? { 'data-bg': a.bg, class: `lt-bg-${a.bg}` } : {}),
  },
};

/** اختصارات Word: Ctrl+E/R/L/J للمحاذاة، وTab في القائمة يُعمّق البند وفي الفقرة يزيحها، وShift+Tab عكسه */
const LetterKeys = Extension.create({
  name: 'letterKeys',
  priority: 1000,
  addKeyboardShortcuts() {
    const ed = this.editor;
    const align = (a: string) => () => (ed.isActive({ textAlign: a }) ? ed.commands.unsetTextAlign() : ed.commands.setTextAlign(a));
    const tab = (deeper: boolean) => () => {
      if (ed.isActive('table')) return false;
      if (ed.isActive('listItem')) {
        if (deeper) ed.commands.sinkListItem('listItem');
        else ed.commands.liftListItem('listItem');
        return true;
      }
      return deeper ? ed.commands.indent() || true : ed.commands.outdent() || true;
    };
    return {
      'Mod-e': align('center'),
      'Mod-r': align('right'),
      'Mod-l': align('left'),
      'Mod-j': align('justify'),
      Tab: tab(true),
      'Shift-Tab': tab(false),
    };
  },
});

export const letterSchemaExtensions = [
  StarterKit.configure({
    blockquote: false,
    code: false,
    codeBlock: false,
    link: false,
    hardBreak: false,
    heading: { levels: [1, 2, 3] },
    horizontalRule: { HTMLAttributes: { class: 'lt-hr' } },
  }),
  TextStyle,
  FontSize,
  FontFamily,
  Color,
  BackgroundColor,
  TextAlign.configure({ types: ['heading', 'paragraph'], alignments: ['center', 'right', 'left', 'justify'], defaultAlignment: null }),
  LetterBlockStyle,
  Table.configure({ resizable: false, HTMLAttributes: { class: 'lt-tbl' } }),
  TableRow,
  // الخلية فقرات فقط (لا قوائم ولا جداول داخلها)
  TableHeader.extend({ content: 'paragraph+', addAttributes() { return { ...this.parent?.(), ...cellAttrs }; } }),
  TableCell.extend({ content: 'paragraph+', addAttributes() { return { ...this.parent?.(), ...cellAttrs }; } }),
  LetterImageNode,
  PageBreakNode,
  LetterKeys,
  KeepCellSelection,
];

// ---------------------------------------------------------------- اللصق
const ptOf = (v: string): number | null => {
  const m = /^([\d.]+)\s*(pt|px|em|rem)?$/i.exec(v.trim());
  if (!m) return null;
  const n = parseFloat(m[1]!);
  const unit = (m[2] ?? 'px').toLowerCase();
  return unit === 'pt' ? n : unit === 'px' ? n * 0.75 : n * 12;
};
const nearestSize = (pt: number) => LETTER_SIZES.reduce((a, b) => (Math.abs(b - pt) < Math.abs(a - pt) ? b : a));
const normHex = (v: string): string | null => {
  const s = v.trim().toLowerCase();
  const rgb = /^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)/.exec(s);
  if (rgb) return `#${[rgb[1], rgb[2], rgb[3]].map((x) => Number(x).toString(16).padStart(2, '0')).join('')}`;
  return /^#[0-9a-f]{6}$/.test(s) ? s : null;
};
/** خط ملصوق ← خط من القائمة إن عُرف اسمه (D217)، وإلا يسقط (الخط الرسمي) */
const pastedFont = (v: string): string => {
  const s = v.toLowerCase();
  const key = s.includes('tajawal') ? 'tajawal' : s.includes('cairo') ? 'cairo' : s.includes('naskh') ? 'naskh' : s.includes('kufi') ? 'kufi' : null;
  return key ? LETTER_FONTS[key].family : '';
};

/**
 * تنظيف ما يُلصق من Word والمتصفح قبل المخطط: قوائم Word (فقرات MsoList بعلامة مخفية ومستوى level) ← قوائم متداخلة حقيقية،
 * و align ← محاذاة، وحجم الخط ← أقرب حجم متاح، والألوان والتظليل تبقى بأي لون (D217) عدا الأسود والأبيض الافتراضيين،
 * والخط يبقى إن كان من القائمة وإلا يسقط.
 */
export function cleanPastedHtml(html: string): string {
  if (typeof DOMParser === 'undefined') return html;
  const doc = new DOMParser().parseFromString(html, 'text/html');
  doc.body.querySelectorAll<HTMLElement>('[align]').forEach((el) => {
    const a = el.getAttribute('align')?.toLowerCase();
    if (a && ['center', 'right', 'left', 'justify'].includes(a)) el.style.textAlign = a;
  });
  doc.body.querySelectorAll<HTMLElement>('[style]').forEach((el) => {
    const st = el.style;
    if (st.fontSize) {
      const pt = ptOf(st.fontSize);
      st.fontSize = pt ? `${nearestSize(pt)}pt` : '';
    }
    // الأسود والأبيض في Word لون النص والصفحة الافتراضيان لا تنسيق
    if (st.color) {
      const c = normHex(st.color);
      st.color = c && c !== '#000000' ? c : '';
    }
    const bg = st.backgroundColor || st.background;
    st.background = '';
    const h = bg ? normHex(bg) : null;
    st.backgroundColor = h && h !== '#ffffff' && !/rgba\([^)]*,\s*0\s*\)|transparent/.test(bg) ? h : '';
    st.fontFamily = st.fontFamily ? pastedFont(st.fontFamily) : '';
  });
  // قوائم Word: كل فقرة MsoList بند، ومستواها من mso-list: lN levelK
  const stack: HTMLElement[] = [];
  // آخر بند في كل مستوى (تُفتح القائمة الأعمق داخله)
  const liAt: HTMLElement[] = [];
  for (const p of Array.from(doc.body.querySelectorAll<HTMLElement>('p'))) {
    const style = p.getAttribute('style') ?? '';
    const isItem = /mso-list:\s*l\d/i.test(style) || /^MsoListParagraph/i.test(p.className);
    if (!isItem) {
      stack.length = 0;
      continue;
    }
    const level = Math.min(Math.max(1, Number(/level(\d+)/i.exec(style)?.[1] ?? 1)), LETTER_MAX_INDENT + 1) - 1;
    const marker = p.querySelector<HTMLElement>('[style*="mso-list:Ignore"], [style*="mso-list: Ignore"]');
    const sign = (marker?.textContent ?? '').replace(/\s| /g, '');
    marker?.remove();
    const tag = /^[0-9٠-٩a-zA-Zأ-ي]+[.)\-]/.test(sign) ? 'OL' : 'UL';
    // قائمة جديدة إن انقطعت الفقرات بين البنود
    if (stack.length && stack[0]!.nextElementSibling !== p) stack.length = 0;
    // لا يُقفز مستوى
    const lv = Math.min(level, stack.length);
    stack.length = Math.min(stack.length, lv + 1);
    if (stack.length === lv + 1 && stack[lv]!.tagName !== tag) stack.length = lv;
    while (stack.length < lv + 1) {
      const list = doc.createElement(tag);
      if (stack.length === 0) p.before(list);
      else liAt[stack.length - 1]!.append(list);
      stack.push(list);
    }
    const li = doc.createElement('li');
    const inner = doc.createElement('p');
    inner.append(...Array.from(p.childNodes));
    li.append(inner);
    stack[lv]!.append(li);
    liAt[lv] = li;
    p.remove();
  }
  return doc.body.innerHTML;
}
