// تحويل نص الكتاب بين كتله المخزَّنة (letters.body، lib/letters.ts) ومستند المحرّر المباشر (spec/86، Tiptap/ProseMirror).
// المحرّر واجهة فقط: يقرأ الكتل ويكتبها بالشكل نفسه، فلا تغيّر في الخادم ولا الـPDF ولا الجوال ولا الكتب القائمة.
// داخل النص: **عريض** و__تسطير__ في الكتل ↔ علامتا bold وunderline في المستند.
import { LETTER_LIMITS, type LetterBlock } from './letters';

/** عقدة مستند بصيغة JSON (مطابقة لـJSONContent في Tiptap دون الاعتماد عليه هنا) */
export interface DocNode {
  type: string;
  attrs?: Record<string, unknown>;
  content?: DocNode[];
  text?: string;
  marks?: { type: string; attrs?: Record<string, unknown> }[];
}

type Mark = 'bold' | 'underline';
const MARK_RE: Record<Mark, RegExp> = { bold: /\*\*(.+?)\*\*/, underline: /__(.+?)__/ };

/** سطر بعلامات ← قطع نصية بتنسيقها (على نهج inlineHtml: أول علامة تبدأ أولاً، وما داخلها يُحلَّل بالطريقة نفسها) */
export function inlineToRuns(x: string, marks: Mark[] = []): { text: string; marks: Mark[] }[] {
  if (!x) return [];
  let best: { m: Mark; at: number; whole: string; inner: string } | null = null;
  for (const m of ['bold', 'underline'] as Mark[]) {
    if (marks.includes(m)) continue;
    const r = MARK_RE[m].exec(x);
    if (r && (!best || r.index < best.at)) best = { m, at: r.index, whole: r[0], inner: r[1]! };
  }
  if (!best) return [{ text: x, marks }];
  return [
    ...(best.at > 0 ? [{ text: x.slice(0, best.at), marks }] : []),
    ...inlineToRuns(best.inner, [...marks, best.m]),
    ...inlineToRuns(x.slice(best.at + best.whole.length), marks),
  ];
}

function inlineNodes(x: string): DocNode[] {
  return inlineToRuns(x).map((r) => ({ type: 'text', text: r.text, ...(r.marks.length ? { marks: r.marks.map((type) => ({ type })) } : {}) }));
}

const para = (x: string, align?: 'center'): DocNode => {
  const content = inlineNodes(x);
  return { type: 'paragraph', ...(align ? { attrs: { textAlign: align } } : {}), ...(content.length ? { content } : {}) };
};

/** الكتل ← مستند المحرّر */
export function blocksToDoc(blocks: LetterBlock[]): DocNode {
  const content: DocNode[] = [];
  for (const b of blocks) {
    if (b.t === 'li' || b.t === 'ul') {
      const type = b.t === 'li' ? 'orderedList' : 'bulletList';
      const last = content[content.length - 1];
      const item: DocNode = { type: 'listItem', content: [para(b.x)] };
      if (last?.type === type) last.content!.push(item);
      else content.push({ type, content: [item] });
    } else if (b.t === 'h') {
      const inner = inlineNodes(b.x);
      content.push({ type: 'heading', attrs: { level: 3, ...(b.align ? { textAlign: b.align } : {}) }, ...(inner.length ? { content: inner } : {}) });
    } else if (b.t === 'p') content.push(para(b.x, b.align));
    else if (b.t === 'img') content.push({ type: 'letterImage', attrs: { n: b.n } });
    else if (b.t === 'tbl') {
      const width = Math.max(1, ...b.rows.map((r) => r.length));
      content.push({
        type: 'table',
        content: b.rows.map((r) => ({
          type: 'tableRow',
          content: Array.from({ length: width }, (_, i) => ({ type: 'tableCell', content: [para(r[i] ?? '')] })),
        })),
      });
    }
  }
  if (!content.length) content.push({ type: 'paragraph' });
  return { type: 'doc', content };
}

/** علامة على النص المحرَّر ← بعلاماتها المخزَّنة؛ تتجاور القطع ذات التنسيق الواحد فتُدمج أولاً */
function nodesToInline(nodes: DocNode[] | undefined): string {
  const runs: { text: string; bold: boolean; underline: boolean }[] = [];
  const walk = (ns: DocNode[] | undefined) => {
    for (const n of ns ?? []) {
      if (n.type === 'text' && n.text) {
        const bold = !!n.marks?.some((m) => m.type === 'bold');
        const underline = !!n.marks?.some((m) => m.type === 'underline');
        const prev = runs[runs.length - 1];
        // الأسطر داخل الكتلة غير مدعومة (كل كتلة سطر)، فالفاصل مسافة
        const text = n.text.replace(/\r?\n/g, ' ');
        if (prev && prev.bold === bold && prev.underline === underline) prev.text += text;
        else runs.push({ text, bold, underline });
      } else if (n.type === 'hardBreak') walk([{ type: 'text', text: ' ' }]);
      else walk(n.content);
    }
  };
  walk(nodes);
  return runs
    .map((r) => {
      // المسافات في طرفي القطعة المنسَّقة تبقى خارج العلامات (وإلا «** نص**» لا يُقرأ عريضاً في Word ولا يهم هنا، لكنه أنظف)
      const m = /^(\s*)(.*?)(\s*)$/s.exec(r.text)!;
      if (!m[2]) return r.text;
      let t = m[2];
      if (r.underline) t = `__${t}__`;
      if (r.bold) t = `**${t}**`;
      return m[1] + t + m[3];
    })
    .join('')
    .trim();
}

const alignOf = (n: DocNode): { align?: 'center' } => (n.attrs?.textAlign === 'center' ? { align: 'center' } : {});

/** مستند المحرّر ← الكتل (الكتلة الفارغة تُسقط كما يُسقط السطر الفارغ في النص) */
export function docToBlocks(doc: DocNode): LetterBlock[] {
  const out: LetterBlock[] = [];
  const textBlock = (n: DocNode, t: 'h' | 'p' | 'li' | 'ul') => {
    const x = nodesToInline(n.content).slice(0, LETTER_LIMITS.text);
    if (x) out.push({ t, x, ...(t === 'h' || t === 'p' ? alignOf(n) : {}) });
  };
  const visit = (n: DocNode) => {
    switch (n.type) {
      case 'paragraph':
        return textBlock(n, 'p');
      case 'heading':
        return textBlock(n, 'h');
      case 'orderedList':
      case 'bulletList':
        for (const item of n.content ?? []) {
          // البند كتلة سطر واحد: فقراته (إن لُصق بند بفقرتين) تُضمّ بمسافة، والقوائم المتداخلة تُسطَّح بنوعها
          const own = (item.content ?? []).filter((c) => c.type !== 'orderedList' && c.type !== 'bulletList');
          const x = own.map((c) => nodesToInline(c.content)).filter(Boolean).join(' ').slice(0, LETTER_LIMITS.text);
          if (x) out.push({ t: n.type === 'orderedList' ? 'li' : 'ul', x });
          for (const sub of (item.content ?? []).filter((c) => c.type === 'orderedList' || c.type === 'bulletList')) visit(sub);
        }
        return;
      case 'letterImage': {
        const num = Number(n.attrs?.n);
        if (Number.isInteger(num) && num >= 1) out.push({ t: 'img', n: num });
        return;
      }
      case 'table': {
        const rows = (n.content ?? [])
          .map((row) =>
            (row.content ?? []).flatMap((cell) => {
              const x = (cell.content ?? []).map((c) => nodesToInline(c.content)).filter(Boolean).join(' ').slice(0, LETTER_LIMITS.cell);
              // الخلية المدموجة (من اللصق) تُفرد خلايا فارغة بعدها فلا تنزاح الأعمدة
              const span = Math.max(1, Number(cell.attrs?.colspan) || 1);
              return [x, ...Array<string>(span - 1).fill('')];
            }).slice(0, LETTER_LIMITS.cols),
          )
          .filter((r) => r.length);
        // جدول كل خلاياه فارغة لا يُحفظ
        if (rows.some((r) => r.some(Boolean))) out.push({ t: 'tbl', rows: rows.slice(0, LETTER_LIMITS.rows) });
        return;
      }
      default:
        for (const c of n.content ?? []) visit(c);
    }
  };
  for (const c of doc.content ?? []) visit(c);
  return out;
}

/** أرقام الصور المستعملة في النص */
export function usedImageNumbers(blocks: LetterBlock[]): Set<number> {
  return new Set(blocks.flatMap((b) => (b.t === 'img' ? [b.n] : [])));
}
