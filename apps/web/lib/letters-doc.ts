// تحويل نص الكتاب بين كتله المخزَّنة (letters.body، lib/letters.ts) ومستند المحرّر المباشر (spec/86 وD202 spec/87، Tiptap/ProseMirror).
// المحرّر واجهة: يقرأ الكتل ويكتبها. التنسيق الأساسي (عريض وتسطير) في x بعلاماته (**…** و__…__) كما كان، والتنسيق المتقدم
// (مائل، شطب، حجم، لون، تظليل، محاذاة، إزاحة، تباعد، دمج خلايا…) حقول اختيارية تُضاف فقط حين تُستعمل، فالكتاب الذي لا يستعملها لا يتغير.
import {
  LETTER_CELL_BG,
  LETTER_COLORS,
  LETTER_HIGHLIGHTS,
  LETTER_LIMITS,
  LETTER_LINE_HEIGHTS,
  LETTER_MAX_INDENT,
  LETTER_SIZES,
  type LetterAlign,
  type LetterBlock,
  type LetterCellBg,
  type LetterCellStyle,
  type LetterColor,
  type LetterHighlight,
  type LetterRun,
  type LetterTableBlock,
  type LetterTextBlock,
  isHexColor,
} from './letters';
import { LETTER_FONTS, type LetterFontKey } from './letter-fonts';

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

// ---------------------------------------------------------------- القطع ↔ عُقد النص
const hexKey = <K extends string>(table: Record<K, string>, v: unknown): K | undefined => {
  if (typeof v !== 'string') return undefined;
  const s = v.trim().toLowerCase();
  return (Object.keys(table) as K[]).find((k) => table[k].toLowerCase() === s);
};

/** لون CSS ← #rrggbb بأحرف صغيرة (rgb() أيضاً)، أو undefined */
function toHex(v: unknown): string | undefined {
  if (typeof v !== 'string') return undefined;
  const s = v.trim().toLowerCase();
  const rgb = /^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*(?:,\s*([\d.]+)\s*)?\)$/.exec(s);
  if (rgb) {
    // الشفاف تماماً ليس لوناً
    if (rgb[4] !== undefined && Number(rgb[4]) === 0) return undefined;
    return '#' + [rgb[1], rgb[2], rgb[3]].map((x) => Math.min(255, Number(x)).toString(16).padStart(2, '0')).join('');
  }
  const short = /^#([0-9a-f])([0-9a-f])([0-9a-f])$/.exec(s);
  if (short) return '#' + short.slice(1).map((x) => x + x).join('');
  return isHexColor(s) ? s : undefined;
}

/** اسم الخط في المحرّر ← مفتاحه في القائمة (أو undefined للرسمي وغيره) */
function fontKey(v: unknown): LetterFontKey | undefined {
  if (typeof v !== 'string') return undefined;
  const s = v.replace(/["']/g, '').toLowerCase();
  return (Object.keys(LETTER_FONTS) as LetterFontKey[]).find((k) => s.split(',')[0]!.trim() === LETTER_FONTS[k].family.toLowerCase());
}

function runToNode(r: LetterRun): DocNode {
  const marks: NonNullable<DocNode['marks']> = [];
  if (r.b) marks.push({ type: 'bold' });
  if (r.u) marks.push({ type: 'underline' });
  if (r.i) marks.push({ type: 'italic' });
  if (r.s) marks.push({ type: 'strike' });
  const style: Record<string, string> = {};
  if (r.z) style.fontSize = `${r.z}pt`;
  if (r.c) style.color = Object.hasOwn(LETTER_COLORS, r.c) ? LETTER_COLORS[r.c as LetterColor] : r.c;
  if (r.hl) style.backgroundColor = Object.hasOwn(LETTER_HIGHLIGHTS, r.hl) ? LETTER_HIGHLIGHTS[r.hl as LetterHighlight] : r.hl;
  if (r.f && Object.hasOwn(LETTER_FONTS, r.f)) style.fontFamily = LETTER_FONTS[r.f].family;
  if (Object.keys(style).length) marks.push({ type: 'textStyle', attrs: style });
  return { type: 'text', text: r.x, ...(marks.length ? { marks } : {}) };
}

function inlineNodes(b: { x: string; r?: LetterRun[] }): DocNode[] {
  if (b.r?.length) return b.r.filter((r) => r.x).map(runToNode);
  return inlineToRuns(b.x).map((r) => runToNode({ x: r.text, ...(r.marks.includes('bold') ? { b: 1 as const } : {}), ...(r.marks.includes('underline') ? { u: 1 as const } : {}) }));
}

const sameStyle = (a: LetterRun, b: LetterRun) => a.b === b.b && a.u === b.u && a.i === b.i && a.s === b.s && a.z === b.z && a.c === b.c && a.hl === b.hl && a.f === b.f;

/** عُقد النص ← قطع بتنسيقها (المتجاورة المتشابهة تُدمج، والأسطر داخل الكتلة مسافة، وطرفا الكتلة يُقصّان) */
function nodesToRuns(nodes: DocNode[] | undefined, sizes = true): LetterRun[] {
  const runs: LetterRun[] = [];
  const walk = (ns: DocNode[] | undefined) => {
    for (const n of ns ?? []) {
      if (n.type === 'text' && n.text) {
        const r: LetterRun = { x: n.text.replace(/\r?\n/g, ' ') };
        for (const m of n.marks ?? []) {
          if (m.type === 'bold') r.b = 1;
          else if (m.type === 'underline') r.u = 1;
          else if (m.type === 'italic') r.i = 1;
          else if (m.type === 'strike') r.s = 1;
          else if (m.type === 'textStyle') {
            const z = Math.round(parseFloat(String(m.attrs?.fontSize ?? '')));
            if (sizes && (LETTER_SIZES as readonly number[]).includes(z)) r.z = z;
            // لون الهوية بمفتاحه، وغيره لون حر #rrggbb (D218)، وما سوى ذلك يسقط
            const c = hexKey<LetterColor>(LETTER_COLORS, m.attrs?.color) ?? toHex(m.attrs?.color);
            if (c) r.c = c;
            const hl = hexKey<LetterHighlight>(LETTER_HIGHLIGHTS, m.attrs?.backgroundColor) ?? toHex(m.attrs?.backgroundColor);
            if (hl) r.hl = hl;
            const font = fontKey(m.attrs?.fontFamily);
            if (font) r.f = font;
          }
        }
        const prev = runs[runs.length - 1];
        if (prev && sameStyle(prev, r)) prev.x += r.x;
        else runs.push(r);
      } else if (n.type === 'hardBreak') walk([{ type: 'text', text: ' ' }]);
      else walk(n.content);
    }
  };
  walk(nodes);
  if (runs.length) {
    runs[0]!.x = runs[0]!.x.replace(/^\s+/, '');
    runs[runs.length - 1]!.x = runs[runs.length - 1]!.x.replace(/\s+$/, '');
  }
  return runs.filter((r) => r.x);
}

/** القطع ← نص بعلامات العريض والتسطير (x: ما يقرؤه من لا يعرف التنسيق المتقدم) */
export function runsToMarkup(runs: LetterRun[]): string {
  return runs
    .map((r) => {
      // المسافات في طرفي القطعة المنسَّقة تبقى خارج العلامات
      const m = /^(\s*)(.*?)(\s*)$/s.exec(r.x)!;
      if (!m[2]) return r.x;
      let t = m[2];
      if (r.u) t = `__${t}__`;
      if (r.b) t = `**${t}**`;
      return m[1] + t + m[3];
    })
    .join('');
}

const isRich = (runs: LetterRun[]) => runs.some((r) => r.i || r.s || r.z || r.c || r.hl || r.f);

/** x دائماً، وr فقط إن كان فيه تنسيق متقدم */
function textFields(runs: LetterRun[], max: number): { x: string; r?: LetterRun[] } {
  const x = runsToMarkup(runs).slice(0, max);
  return isRich(runs) ? { x, r: runs } : { x };
}

/** فقرات متتالية (بند أو خلية) ← قطع سطر واحد يفصلها مسافة */
function paragraphsToRuns(ps: DocNode[], sizes = true): LetterRun[] {
  return nodesToRuns(
    ps.flatMap((p, k) => [...(k > 0 ? [{ type: 'text', text: ' ' }] : []), ...(p.content ?? [])]),
    sizes,
  );
}

// ---------------------------------------------------------------- الكتل ← المستند
const ALIGNS: LetterAlign[] = ['center', 'right', 'left', 'justify'];

function blockAttrs(b: LetterTextBlock): Record<string, unknown> {
  return {
    ...(b.align ? { textAlign: b.align } : {}),
    ...(b.ind ? { indent: b.ind } : {}),
    ...(b.lh ? { lineHeight: b.lh } : {}),
  };
}

const para = (b: { x: string; r?: LetterRun[] }, attrs: Record<string, unknown> = {}): DocNode => {
  const content = inlineNodes(b);
  return { type: 'paragraph', ...(Object.keys(attrs).length ? { attrs } : {}), ...(content.length ? { content } : {}) };
};

/** البنود المتتالية بمستوياتها (ind) ← قوائم متداخلة */
function listsToNodes(items: LetterTextBlock[]): DocNode[] {
  const out: DocNode[] = [];
  const stack: { list: DocNode; last: DocNode | null }[] = [];
  for (const b of items) {
    const type = b.t === 'li' ? 'orderedList' : 'bulletList';
    // لا يُقفز مستوى: البند لا يتعمق أكثر من مستوى واحد تحت ما قبله
    const level = Math.min(Math.max(0, b.ind ?? 0), LETTER_MAX_INDENT, stack.length);
    stack.length = Math.min(stack.length, level + 1);
    if (stack.length === level + 1 && stack[level]!.list.type !== type) stack.length = level;
    if (stack.length === level) {
      const list: DocNode = { type, content: [] };
      if (level === 0) out.push(list);
      else stack[level - 1]!.last!.content!.push(list);
      stack.push({ list, last: null });
    }
    const item: DocNode = { type: 'listItem', content: [para(b, b.lh ? { lineHeight: b.lh } : {})] };
    stack[level]!.list.content!.push(item);
    stack[level]!.last = item;
  }
  return out;
}

function tableToNode(b: LetterTableBlock): DocNode {
  const width = Math.max(1, ...b.rows.map((r) => r.length));
  const covered = new Set<string>();
  const span = new Map<string, [number, number]>();
  for (const [r, c, rs, cs] of b.m ?? []) {
    if (rs * cs <= 1) continue;
    span.set(`${r},${c}`, [rs, cs]);
    for (let i = r; i < r + rs; i++) for (let j = c; j < c + cs; j++) if (i !== r || j !== c) covered.add(`${i},${j}`);
  }
  const style = new Map((b.cs ?? []).map((s) => [`${s.r},${s.c}`, s]));
  const head = b.hd !== 0;
  return {
    type: 'table',
    content: b.rows.map((row, r) => ({
      type: 'tableRow',
      content: Array.from({ length: width }, (_, c) => c)
        .filter((c) => !covered.has(`${r},${c}`))
        .map((c) => {
          const [rs, cs] = span.get(`${r},${c}`) ?? [1, 1];
          const st = style.get(`${r},${c}`);
          const attrs = { ...(cs > 1 ? { colspan: cs } : {}), ...(rs > 1 ? { rowspan: rs } : {}), ...(st?.a ? { align: st.a } : {}), ...(st?.bg ? { bg: st.bg } : {}) };
          return {
            type: head && r === 0 ? 'tableHeader' : 'tableCell',
            ...(Object.keys(attrs).length ? { attrs } : {}),
            content: [para(st?.runs?.length ? { x: row[c] ?? '', r: st.runs } : { x: row[c] ?? '' })],
          };
        }),
    })),
  };
}

/** الكتل ← مستند المحرّر */
export function blocksToDoc(blocks: LetterBlock[]): DocNode {
  const content: DocNode[] = [];
  for (let i = 0; i < blocks.length; i++) {
    const b = blocks[i]!;
    if (b.t === 'li' || b.t === 'ul') {
      const items: LetterTextBlock[] = [];
      while (i < blocks.length && (blocks[i]!.t === 'li' || blocks[i]!.t === 'ul')) items.push(blocks[i++] as LetterTextBlock);
      i--;
      content.push(...listsToNodes(items));
    } else if (b.t === 'h') {
      const inner = inlineNodes(b);
      content.push({ type: 'heading', attrs: { level: b.lv ?? 3, ...blockAttrs(b) }, ...(inner.length ? { content: inner } : {}) });
    } else if (b.t === 'p') content.push(para(b, blockAttrs(b)));
    else if (b.t === 'img') content.push({ type: 'letterImage', attrs: { n: b.n } });
    else if (b.t === 'hr') content.push({ type: 'horizontalRule' });
    else if (b.t === 'pb') content.push({ type: 'pageBreak' });
    else if (b.t === 'tbl') content.push(tableToNode(b));
  }
  if (!content.length) content.push({ type: 'paragraph' });
  return { type: 'doc', content };
}

// ---------------------------------------------------------------- المستند ← الكتل
function readAttrs(n: DocNode, t: 'h' | 'p'): Partial<LetterTextBlock> {
  const a = n.attrs ?? {};
  const out: Partial<LetterTextBlock> = {};
  if (ALIGNS.includes(a.textAlign as LetterAlign)) out.align = a.textAlign as LetterAlign;
  const ind = Number(a.indent);
  if (Number.isInteger(ind) && ind > 0) out.ind = Math.min(ind, LETTER_MAX_INDENT);
  const lh = Number(a.lineHeight);
  if ((LETTER_LINE_HEIGHTS as readonly number[]).includes(lh)) out.lh = lh;
  if (t === 'h') {
    const lv = Number(a.level);
    if (lv === 1 || lv === 2) out.lv = lv;
  }
  return out;
}

/** جدول المحرّر ← كتلة: شبكة كاملة (الخلية المغطاة بدمج فارغة) وقائمة الدمج وتنسيق الخلايا */
function tableToBlock(n: DocNode): LetterTableBlock | null {
  const rowsN = (n.content ?? []).slice(0, LETTER_LIMITS.rows);
  const grid: string[][] = [];
  const occupied = new Set<string>();
  const m: [number, number, number, number][] = [];
  const cs: LetterCellStyle[] = [];
  let head = rowsN.length > 0;
  rowsN.forEach((row, r) => {
    grid[r] ??= [];
    let c = 0;
    for (const cell of row.content ?? []) {
      while (occupied.has(`${r},${c}`)) c++;
      if (c >= LETTER_LIMITS.cols) break;
      if (r === 0 && cell.type !== 'tableHeader') head = false;
      const colspan = Math.max(1, Math.min(Number(cell.attrs?.colspan) || 1, LETTER_LIMITS.cols - c));
      const rowspan = Math.max(1, Math.min(Number(cell.attrs?.rowspan) || 1, rowsN.length - r));
      // حجم الخط في الجدول للملاءمة عند الرسم لا للكاتب
      const { x, r: rich } = textFields(paragraphsToRuns(cell.content ?? [], false), LETTER_LIMITS.cell);
      grid[r]![c] = x;
      for (let i = r; i < r + rowspan; i++)
        for (let j = c; j < c + colspan; j++) {
          occupied.add(`${i},${j}`);
          if (i !== r || j !== c) (grid[i] ??= [])[j] = '';
        }
      if (rowspan > 1 || colspan > 1) m.push([r, c, rowspan, colspan]);
      const a = cell.attrs?.align;
      const bg = cell.attrs?.bg;
      const st: LetterCellStyle = { r, c };
      if (a === 'right' || a === 'center' || a === 'left') st.a = a;
      if (typeof bg === 'string' && Object.hasOwn(LETTER_CELL_BG, bg)) st.bg = bg as LetterCellBg;
      if (rich) st.runs = rich;
      if (st.a || st.bg || st.runs) cs.push(st);
      c += colspan;
    }
  });
  const width = Math.min(LETTER_LIMITS.cols, Math.max(0, ...grid.map((r) => r.length)));
  const rows = grid.map((r) => Array.from({ length: width }, (_, j) => r[j] ?? '')).filter((r) => r.length);
  // جدول كل خلاياه فارغة لا يُحفظ
  if (!rows.some((r) => r.some(Boolean))) return null;
  return { t: 'tbl', rows, ...(m.length ? { m } : {}), ...(head ? {} : { hd: 0 as const }), ...(cs.length ? { cs } : {}) };
}

/** مستند المحرّر ← الكتل (الكتلة الفارغة تُسقط كما يُسقط السطر الفارغ في النص) */
export function docToBlocks(doc: DocNode): LetterBlock[] {
  const out: LetterBlock[] = [];
  const textBlock = (n: DocNode, t: 'h' | 'p') => {
    const f = textFields(nodesToRuns(n.content), LETTER_LIMITS.text);
    if (f.x) out.push({ t, ...f, ...readAttrs(n, t) });
  };
  const visitList = (n: DocNode, level: number) => {
    for (const item of n.content ?? []) {
      // البند كتلة سطر واحد: فقراته (إن لُصق بند بفقرتين) تُضمّ بمسافة، والقوائم داخله بمستوى أعمق
      const own = (item.content ?? []).filter((c) => c.type !== 'orderedList' && c.type !== 'bulletList');
      const f = textFields(paragraphsToRuns(own), LETTER_LIMITS.text);
      const lh = Number(own[0]?.attrs?.lineHeight);
      if (f.x)
        out.push({
          t: n.type === 'orderedList' ? 'li' : 'ul',
          ...f,
          ...(level ? { ind: Math.min(level, LETTER_MAX_INDENT) } : {}),
          ...((LETTER_LINE_HEIGHTS as readonly number[]).includes(lh) ? { lh } : {}),
        });
      for (const sub of (item.content ?? []).filter((c) => c.type === 'orderedList' || c.type === 'bulletList')) visitList(sub, level + 1);
    }
  };
  const visit = (n: DocNode) => {
    switch (n.type) {
      case 'paragraph':
        return textBlock(n, 'p');
      case 'heading':
        return textBlock(n, 'h');
      case 'orderedList':
      case 'bulletList':
        return visitList(n, 0);
      case 'horizontalRule':
        return void out.push({ t: 'hr', x: '' });
      case 'pageBreak':
        return void out.push({ t: 'pb', x: '' });
      case 'letterImage': {
        const num = Number(n.attrs?.n);
        if (Number.isInteger(num) && num >= 1) out.push({ t: 'img', n: num });
        return;
      }
      case 'table': {
        const t = tableToBlock(n);
        if (t) out.push(t);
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
