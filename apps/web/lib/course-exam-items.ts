// درجة اختبار الدورة (spec/120): من 100 مباشرة، أو بنود يكتبها المعلم بدرجاتها العظمى ومجموعها 100.
import { gradeFromBands, parseMark } from './program-exam';
import type { GradeBand } from './grade-bands';

export interface ExamItemDraft {
  label: string;
  max: string;
}
export type ExamItemsMode = 'full' | 'items';

export const MAX_ITEMS = 10;
export const SUGGESTED_ITEMS: ExamItemDraft[] = [
  { label: 'الاختبار النظري', max: '30' },
  { label: 'الاختبار العملي', max: '60' },
  { label: 'الالتزام', max: '10' },
];

const clean = (s: string) => s.trim().replace(/\s+/g, ' ');
const round2 = (n: number) => Math.round(n * 100) / 100;

export const itemsTotal = (items: ExamItemDraft[]) => round2(items.reduce((s, i) => s + (parseMark(i.max) ?? 0), 0));

/** أول خطأ في التقسيم، أو null إن صلح */
export function itemsError(items: ExamItemDraft[]): string | null {
  if (!items.length) return 'أضف بنداً واحداً على الأقل';
  if (items.some((i) => !clean(i.label))) return 'اكتب اسم كل بند';
  if (new Set(items.map((i) => clean(i.label))).size !== items.length) return 'لا يتكرر اسم البند';
  const bad = items.find((i) => {
    const n = parseMark(i.max);
    return n === null || n <= 0 || round2(n) !== n;
  });
  if (bad) return `الدرجة العظمى لبند «${clean(bad.label)}» رقم أكبر من 0`;
  const t = itemsTotal(items);
  return t === 100 ? null : `مجموع البنود ${t}، ويجب أن يكون 100`;
}

/** ما يُرسل إلى الخادم: null = درجة واحدة من 100 */
export const itemsPayload = (mode: ExamItemsMode, items: ExamItemDraft[]) =>
  mode === 'full' ? null : items.map((i) => ({ label: clean(i.label), max: parseMark(i.max)! }));

export interface ScoringCriteria {
  items: { key: string; label: string; weight: number; max: number }[];
  penalties?: { mistake?: number; hesitation?: number };
  pass_mark: number;
}

export const hasPenalties = (c: ScoringCriteria) => !!(c.penalties?.mistake || c.penalties?.hesitation);

/** معاينة فورية تطابق private.compute_exam_result؛ null ما لم تكتمل البنود بدرجات صالحة */
export function liveResult(c: ScoringCriteria, bands: GradeBand[], scores: Record<string, string>, mistakes = 0, hesitations = 0) {
  let sum = 0;
  for (const it of c.items) {
    const n = parseMark(scores[it.key] ?? '');
    if (n === null || n > it.max) return null;
    sum += (it.weight * n) / it.max;
  }
  return gradeFromBands(sum - mistakes * (c.penalties?.mistake ?? 0) - hesitations * (c.penalties?.hesitation ?? 0), bands, c.pass_mark);
}
