// مقارنات لوحة الأوائل (D104، D163) وتعطيل برامج فيها (D185 (9)): مصدر واحد للصفحة والتصدير.
// البرنامج المعطَّل في مقارنة لا يدخلها ويبقى في غيرها وفي الترتيب الكامل.

export interface LeaderboardRowBase {
  program: string | null;
  score: number;
  sessions: number;
  new_pages: number;
  review_pages: number;
  reading_pages: number;
  tathbeet_pages: number;
}

export type CategoryKey = 'score' | 'sessions' | 'new_pages' | 'review_pages' | 'reading_pages' | 'tathbeet_pages';

export const CATEGORIES: { key: CategoryKey; title: string; unit: string; exportUnit: string }[] = [
  { key: 'score', title: 'الأكثر اجتهاداً', unit: 'نقطة', exportUnit: 'النقاط' },
  { key: 'sessions', title: 'الأكثر تسميعاً', unit: 'تسميعة', exportUnit: 'التسميعات' },
  { key: 'new_pages', title: 'الأكثر حفظاً', unit: 'صفحة', exportUnit: 'الصفحات' },
  { key: 'review_pages', title: 'الأكثر مراجعة', unit: 'صفحة', exportUnit: 'الصفحات' },
  { key: 'reading_pages', title: 'الأكثر قراءة عربية', unit: 'صفحة', exportUnit: 'الصفحات' },
  { key: 'tathbeet_pages', title: 'الأكثر تثبيتاً', unit: 'صفحة', exportUnit: 'الصفحات' },
];

export type ProgramsOff = Partial<Record<CategoryKey, string[]>>;

/** صفوف المقارنة: بلا البرامج المعطَّلة فيها */
export function categoryRows<R extends LeaderboardRowBase>(rows: R[], key: CategoryKey, off: ProgramsOff | null | undefined): R[] {
  const blocked = off?.[key] ?? [];
  return blocked.length ? rows.filter((r) => !r.program || !blocked.includes(r.program)) : rows;
}

/** أعلى N في المقارنة بقيمة موجبة */
export function topOf<R extends LeaderboardRowBase>(rows: R[], key: CategoryKey, off: ProgramsOff | null | undefined, n = 5): R[] {
  return [...categoryRows(rows, key, off)].sort((a, b) => Number(b[key]) - Number(a[key])).filter((r) => Number(r[key]) > 0).slice(0, n);
}
