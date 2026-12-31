// عرض الدورات (spec/136): التواريخ والترتيب والتصفية. الحالة نفسها من القاعدة (course_states، D275).
import { arabicIncludes } from './arabic';
import { courseNote, type CourseState, type CourseView } from './course-states';

/** الدورة بحالتها وتاريخيها */
export type CourseRow = CourseState & { start_date: string | null; end_date: string | null };

type Dates = { start_date: string | null; end_date: string | null };
/** تاريخا الدورة: من بياناتها، وإلا من ملف الحلقة (D112) */
export function courseDates(c: { start_date: string | null; plan_end_date: string | null; courses: unknown }): Dates {
  const k = (Array.isArray(c.courses) ? c.courses[0] : c.courses) as Dates | null | undefined;
  return { start_date: k?.start_date ?? c.start_date ?? null, end_date: k?.end_date ?? c.plan_end_date ?? null };
}

/** 2026-10-05 ← 2026/10/05 */
export const ymd = (d: string | null): string => (d ? d.slice(0, 10).replace(/-/g, '/') : '—');

/** تمييز العدد: 1 خريج، 2 خريجان، 3–10 خريجين، 11–99 خريجاً */
export function graduatesWord(n: number): string {
  const m = n % 100;
  if (n === 2) return 'خريجان';
  return m >= 3 && m <= 10 ? 'خريجين' : m >= 11 ? 'خريجاً' : 'خريج';
}

/** «ما بقي لإنهائها» للدورة غير المنتهية؛ بلا مرحلة = لا اختبار نهائياً لها بعد */
export const courseRemaining = (c: CourseState): string => courseNote(c) ?? 'لم يُنشأ اختبار نهائي';

/** ملاحظات تحت اسم المنتهية: التاريخ والخريجون لهما عموداهما */
export function finishedFlags(c: CourseState): string | null {
  return [c.enrolled ? `ما زال مسجَّلاً: ${c.enrolled}` : null, c.archived ? 'مؤرشفة' : null].filter(Boolean).join(' · ') || null;
}

/** المنتهية: الأحدث اختباراً أولاً. غيرها: بالمركز ثم الاسم ثم الكود */
export function sortCourses(rows: CourseRow[], view: CourseView, centerName: (id: string) => string): CourseRow[] {
  const byName = (a: CourseState, b: CourseState) =>
    centerName(a.center_id).localeCompare(centerName(b.center_id), 'ar') || a.name.localeCompare(b.name, 'ar') || (a.sub_code ?? '').localeCompare(b.sub_code ?? '');
  return [...rows].sort((a, b) => (view === 'finished' ? (b.exam_date ?? '').localeCompare(a.exam_date ?? '') : 0) || byName(a, b));
}

/** المسار الزمني: القائمة بأقرب نهاية، والمنتهية بأحدثها، وبلا تاريخ آخراً */
export function sortByEnd(rows: CourseRow[], view: CourseView): CourseRow[] {
  const dir = view === 'finished' ? -1 : 1;
  return [...rows].sort((a, b) => (a.end_date && b.end_date ? dir * a.end_date.localeCompare(b.end_date) : Number(!a.end_date) - Number(!b.end_date)));
}

export function filterCourses(rows: CourseRow[], center: string, query: string, centerName: (id: string) => string): CourseRow[] {
  const q = query.trim().toLowerCase();
  return rows.filter((c) => (!center || c.center_id === center) && (!q || arabicIncludes(`${c.name} ${c.sub_code ?? ''} ${c.group_note ?? ''} ${c.teacher ?? ''} ${centerName(c.center_id)}`, q)));
}
