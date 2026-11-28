// من نتيجة الاستيراد إلى كتل الكتاب (spec/85)، في المتصفح بعد اختيار الكاتب: الجداول المختارة بأعمدتها (15 على الأكثر، ق-3)،
// والجدول فوق 300 صف يُقسَّم بتكرار رأسه، والخلية فوق 500 حرف تُقتطع، والفقرة الطويلة تُقسَّم، والصور بأرقامها في الكتاب.
// كل ما يُغيَّر يُبلَّغ به الكاتب (لا حذف صامت).
import { LETTER_LIMITS, type LetterBlock } from '@/lib/letters';
import type { ImportBlock } from './types';

export interface TableChoice {
  include: boolean;
  /** أرقام الأعمدة المختارة (من 0) */
  cols: number[];
}

/** الاختيار الافتراضي للجدول: مضمَّن، وأول 15 عموداً */
export function defaultChoice(rows: string[][]): TableChoice {
  const width = Math.max(0, ...rows.map((r) => r.length));
  return { include: true, cols: Array.from({ length: Math.min(width, LETTER_LIMITS.cols) }, (_, i) => i) };
}

export const tableWidth = (rows: string[][]) => Math.max(0, ...rows.map((r) => r.length));

/** خلية «-» أو «:» وحدها تُقرأ فاصلاً في نص الجدول، فتصير شرطة طويلة */
const cell = (c: string) => (/^[\s:-]+$/.test(c) && c.trim() ? '—' : c.trim());

/** يقسم نصاً طويلاً عند نهاية جملة أو فراغ */
export function splitText(x: string, max: number = LETTER_LIMITS.text): string[] {
  const out: string[] = [];
  let rest = x.trim();
  while (rest.length > max) {
    const slice = rest.slice(0, max);
    const at = Math.max(slice.lastIndexOf('. '), slice.lastIndexOf('، '), slice.lastIndexOf('؛ '));
    const cut = at > max * 0.5 ? at + 1 : slice.lastIndexOf(' ') > max * 0.5 ? slice.lastIndexOf(' ') : max;
    out.push(rest.slice(0, cut).trim());
    rest = rest.slice(cut).trim();
  }
  if (rest) out.push(rest);
  return out;
}

export function finalizeImport(
  blocks: ImportBlock[],
  choices: Map<number, TableChoice>,
  imageN: Map<number, number>,
  room: number = LETTER_LIMITS.blocks,
): { blocks: LetterBlock[]; warnings: string[] } {
  const out: LetterBlock[] = [];
  let cut = 0;
  let split = 0;
  let cols = 0;
  blocks.forEach((b, i) => {
    if (b.t === 'img') {
      const n = imageN.get(b.k);
      if (n) out.push({ t: 'img', n });
      return;
    }
    if (b.t === 'tbl') {
      const ch = choices.get(i) ?? defaultChoice(b.rows);
      if (!ch.include) return;
      const pick = [...new Set(ch.cols)].sort((p, q) => p - q);
      if (pick.length > LETTER_LIMITS.cols) cols++;
      const use = pick.slice(0, LETTER_LIMITS.cols);
      const rows = b.rows
        .map((r) =>
          use.map((c) => {
            const v = cell(r[c] ?? '');
            if (v.length <= LETTER_LIMITS.cell) return v;
            cut++;
            return `${v.slice(0, LETTER_LIMITS.cell - 1)}…`;
          }),
        )
        .filter((r) => r.some((c) => c));
      if (!rows.length) return;
      if (b.heading && b.title) out.push({ t: 'h', x: b.title });
      const [head, ...body] = rows;
      const per = LETTER_LIMITS.rows - 1;
      if (body.length > per) split++;
      for (let k = 0; k < Math.max(1, body.length); k += per) out.push({ t: 'tbl', rows: [head!, ...body.slice(k, k + per)] });
      return;
    }
    for (const x of splitText(b.x)) if (x) out.push(b.align ? { t: b.t, x, align: b.align } : { t: b.t, x });
  });
  const warnings: string[] = [];
  if (split) warnings.push(`جدول أطول من ${LETTER_LIMITS.rows} صف قُسِّم إلى جداول متتابعة برأسه`);
  if (cols) warnings.push(`أُخذ أول ${LETTER_LIMITS.cols} عموداً من الأعمدة المختارة`);
  if (cut) warnings.push(`${cut} خلية أطول من ${LETTER_LIMITS.cell} حرف اقتُطعت`);
  if (out.length > room) {
    warnings.push(`النص أطول من حد الكتاب (${LETTER_LIMITS.blocks} فقرة وجدول): أُدرج أوله فقط`);
    out.length = Math.max(0, room);
  }
  return { blocks: out, warnings };
}
