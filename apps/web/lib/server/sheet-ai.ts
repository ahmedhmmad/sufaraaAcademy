// اقتراح قراءة خلايا تقرير المعلم غير المفهومة بالذكاء الاصطناعي (D225 م-3). لا يُرسل إلا نص الخلية ونوع عمودها (بلا اسم ولا بيانات
// شخصية)، والرد يُقبل فقط إن قرأه المحلل نفسه (parseEnd/programOf) قراءة سليمة؛ المجاني أولاً، والاحتياطي المدفوع لما فشل فيه فقط.
import { SURAHS } from '@/lib/quran';
import { parseEnd, type ProgramCode } from '@/lib/import/teacher-month-sheet';

export interface AiCell {
  id: string;
  column: 'range' | 'program';
  text: string;
}
export interface AiSuggestion {
  id: string;
  value: string;
  model: string;
}

const PROGRAMS: ProgramCode[] = ['hifz', 'arabic_reading', 'tathbeet', 'tajweed_improvement'];

export const SYSTEM_PROMPT = [
  'You fix single cells copied from an Arabic Quran-memorization monthly report. Each cell is one of:',
  '- range: a Quran position (surah name, optionally an ayah number, or the word تمت meaning the surah was completed), or a page of an Arabic reading book.',
  '- program: the student program.',
  'Return ONLY JSON: {"results":[{"id":"<id>","value":"<fixed text>" or null}]} with one result per input cell.',
  'For range cells the value must be exactly one of: "<surah> <ayah>", "<surah> تمت", "<surah>", or "صفحة <N>", using an official surah name from this list:',
  SURAHS.map((s) => s.name).join('، '),
  `For program cells the value must be one of: ${PROGRAMS.join(', ')}; use null if the cell mixes programs or is unclear.`,
  'Never invent numbers that are not in the cell. If unsure, use null.',
].join('\n');

export function userPrompt(cells: AiCell[]): string {
  return JSON.stringify({ cells: cells.map((c) => ({ id: c.id, column: c.column, text: c.text })) });
}

/** القيمة مقبولة إن قرأها المحلل سليمة: موضع قرآني أو صفحة، أو رمز برنامج معروف */
export function acceptValue(cell: AiCell, value: unknown): string | null {
  if (typeof value !== 'string') return null;
  const v = value.replace(/\s+/g, ' ').trim();
  if (!v || v.length > 60) return null;
  if (cell.column === 'program') return (PROGRAMS as string[]).includes(v) ? v : null;
  const e = parseEnd(v);
  if (!e || e.kind === 'error') return null;
  if (e.kind === 'quran' && e.fuzzy) return null;
  return v;
}

export function parseModelOutput(text: string, cells: AiCell[], model: string): AiSuggestion[] {
  const m = text.match(/\{[\s\S]*\}/);
  if (!m) return [];
  let json: { results?: { id?: unknown; value?: unknown }[] };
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
    if (v && v !== cell.text.trim()) out.push({ id: cell.id, value: v, model });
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
