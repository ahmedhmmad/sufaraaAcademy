// spec/125: تصفية قائمة الطاقم بصفة المعلم. «تحفيظ» و«دورات» تعنيان الصفة وحدها.
import type { TeachingKind } from './server/teaching-kinds';

export const KIND_FILTERS = [
  ['hifz', 'معلم تحفيظ فقط'],
  ['course', 'معلم دورات فقط'],
  ['both', 'يجمع بينهما'],
] as const;

export function matchesKindFilter(kinds: readonly TeachingKind[] | undefined, filter: string | undefined): boolean {
  if (!filter) return true;
  if (!kinds?.length) return false;
  if (filter === 'both') return kinds.includes('hifz') && kinds.includes('course');
  return kinds.length === 1 && kinds[0] === filter;
}
