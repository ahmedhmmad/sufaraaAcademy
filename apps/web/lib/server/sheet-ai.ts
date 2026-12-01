// اقتراح قراءة خلايا تقرير المعلم بالذكاء الاصطناعي (D225 م-3، وتوسيعه بسياق الصف): يُرسل نص الخلية ونوع عمودها وسبب الإرسال
// وخلايا صفها (البرنامج و«من» و«إلى» والصفحات) بلا اسم ولا بيانات شخصية. والرد يُقبل فقط إن قرأه المحلل نفسه قراءة سليمة،
// وكل رقم فيه مكتوب في الصف (أو 1 للبداية وآخر السورة للنهاية)؛ المجاني أولاً، والاحتياطي المدفوع لما فشل فيه فقط.
import { SURAHS } from '@/lib/quran';
import { parseEnd, type ProgramCode } from '@/lib/import/teacher-month-sheet';

export interface AiCell {
  id: string;
  column: 'range' | 'program';
  text: string;
  /** لماذا أُرسلت: رسالة الخطأ أو التنبيه */
  reason?: string;
  /** خلايا الصف نفسه بلا اسم الطالب */
  context?: { program: string; from: string; to: string; pages: string };
}
export interface AiSuggestion {
  id: string;
  value: string;
  model: string;
  /** شرح قصير بالعربية لسبب الاقتراح */
  why?: string;
}

const PROGRAMS: ProgramCode[] = ['hifz', 'arabic_reading', 'tathbeet', 'tajweed_improvement'];

export const SYSTEM_PROMPT = [
  'You fix cells of an Arabic Quran-memorization monthly report. Each input cell has its text, why it was flagged (reason), and the other cells of the same row (context: program, from, to, pages = new pages memorized this month). Each cell is one of:',
  '- range: a Quran position (surah name, optionally an ayah number, or the word تمت meaning the surah was completed), or a page of an Arabic reading book.',
  '- program: the student program.',
  'Return ONLY JSON: {"results":[{"id":"<id>","value":"<fixed text>" or null,"why":"<one short Arabic sentence>"}]} with one result per input cell.',
  'Use the row context: a "from" cell with only a surah name means ayah 1; a "to" cell with only a surah name usually means the end of that surah; if the pages count does not fit the from/to distance, say which cell is likely wrong and fix it only if the row makes the intended value clear.',
  'For range cells the value must be exactly one of: "<surah> <ayah>", "<surah> تمت", "<surah>", or "صفحة <N>", using an official surah name from this list:',
  SURAHS.map((s) => s.name).join('، '),
  `For program cells the value must be one of: ${PROGRAMS.join(', ')}; use null if the cell mixes programs or is unclear.`,
  'Never invent numbers: every number in a value must appear in the row, except ayah 1 at a start or the last ayah of the surah at an end. If unsure, use null.',
].join('\n');

export function userPrompt(cells: AiCell[]): string {
  return JSON.stringify({ cells: cells.map((c) => ({ id: c.id, column: c.column, text: c.text, reason: c.reason, context: c.context })) });
}

const latinDigits = (s: string) => s.replace(/[٠-٩]/g, (d) => String('٠١٢٣٤٥٦٧٨٩'.indexOf(d)));

/** القيمة مقبولة إن قرأها المحلل سليمة: موضع قرآني أو صفحة، أو رمز برنامج معروف */
export function acceptValue(cell: AiCell, value: unknown): string | null {
  if (typeof value !== 'string') return null;
  const v = value.replace(/\s+/g, ' ').trim();
  if (!v || v.length > 60) return null;
  if (cell.column === 'program') return (PROGRAMS as string[]).includes(v) ? v : null;
  const e = parseEnd(v);
  if (!e || e.kind === 'error') return null;
  if (e.kind === 'quran' && e.fuzzy) return null;
  // لا رقم مخترع: كل رقم مكتوب في الخلية أو صفها، أو الآية 1 للبداية أو آخر آية للنهاية
  const seen = new Set((latinDigits([cell.text, ...Object.values(cell.context ?? {})].join(' ')).match(/\d+/g) ?? []).map(Number));
  if (e.kind === 'quran' && e.end.ayah !== null && !e.end.done && !seen.has(e.end.ayah)) {
    const isFrom = cell.id.endsWith(':from');
    const ok = isFrom ? e.end.ayah === 1 : e.end.ayah === SURAHS[e.end.surah - 1]!.count;
    if (!ok) return null;
  }
  if (e.kind === 'page' && !seen.has(e.page)) return null;
  return v;
}

export function parseModelOutput(text: string, cells: AiCell[], model: string): AiSuggestion[] {
  const m = text.match(/\{[\s\S]*\}/);
  if (!m) return [];
  let json: { results?: { id?: unknown; value?: unknown; why?: unknown }[] };
  try {
    json = JSON.parse(m[0]) as typeof json;
  } catch {
    return [];
  }
  const byId = new Map(cells.map((c) => [c.id, c]));
  const out: AiSuggestion[] = [];
  for (const r of json.results ?? []) {
    const cell = typeof r.id === 'string' ? byId.get(r.id) : undefined;
    if (!cell) continue;
    const v = acceptValue(cell, r.value);
    const why = typeof r.why === 'string' ? r.why.replace(/\s+/g, ' ').trim().slice(0, 160) : '';
    if (v && v !== cell.text.trim()) out.push({ id: cell.id, value: v, model, ...(why ? { why } : {}) });
  }
  return out;
}

/** المجاني أولاً، ثم الاحتياطي لما لم يُقرأ فقط (consume يُستدعى قبل كل طلب: الحد الشهري) */
export async function suggestCells(
  cells: AiCell[],
  o: {
    model: string;
    fallback: string | null;
    chat: (model: string, system: string, user: string) => Promise<{ ok: true; text: string } | { ok: false; message: string }>;
    consume: () => Promise<string | null>;
  },
): Promise<{ suggestions: AiSuggestion[]; errors: string[] }> {
  const errors: string[] = [];
  const suggestions: AiSuggestion[] = [];
  let pending = cells;
  for (const model of [o.model, o.fallback].filter((x): x is string => !!x)) {
    if (!pending.length) break;
    const stop = await o.consume();
    if (stop) {
      errors.push(stop);
      break;
    }
    const r = await o.chat(model, SYSTEM_PROMPT, userPrompt(pending));
    if (!r.ok) {
      errors.push(`${model}: ${r.message}`);
      continue;
    }
    const got = parseModelOutput(r.text, pending, model);
    suggestions.push(...got);
    const done = new Set(got.map((g) => g.id));
    pending = pending.filter((c) => !done.has(c.id));
  }
  return { suggestions, errors };
}
