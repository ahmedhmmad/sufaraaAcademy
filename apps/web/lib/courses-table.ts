// جدول الدورات (spec/136): الترتيب والتصفية والمجموع. الحالة نفسها من القاعدة (course_states، D275).
import { arabicIncludes } from './arabic';
import { courseNote, type CourseState, type CourseView } from './course-states';

/** «ما بقي لإنهائها» للدورة غير المنتهية؛ بلا مرحلة = لا اختبار نهائياً لها بعد */
export const courseRemaining = (c: CourseState): string => courseNote(c) ?? 'لم يُنشأ اختبار نهائي';

/** ملاحظات تحت اسم المنتهية: التاريخ والخريجون لهما عموداهما */
export function finishedFlags(c: CourseState): string | null {
  return [c.enrolled ? `ما زال مسجَّلاً: ${c.enrolled}` : null, c.archived ? 'مؤرشفة' : null].filter(Boolean).join(' · ') || null;
}

/** المنتهية: الأحدث اختباراً أولاً. غيرها: بالمركز ثم الاسم ثم الكود */
export function sortCourses(rows: CourseState[], view: CourseView, centerName: (id: string) => string): CourseState[] {
  const byName = (a: CourseState, b: CourseState) =>
    centerName(a.center_id).localeCompare(centerName(b.center_id), 'ar') || a.name.localeCompare(b.name, 'ar') || (a.sub_code ?? '').localeCompare(b.sub_code ?? '');
  return [...rows].sort((a, b) => (view === 'finished' ? (b.exam_date ?? '').localeCompare(a.exam_date ?? '') : 0) || byName(a, b));
}

export function filterCourses(rows: CourseState[], center: string, query: string, centerName: (id: string) => string): CourseState[] {
  const q = query.trim().toLowerCase();
  return rows.filter((c) => (!center || c.center_id === center) && (!q || arabicIncludes(`${c.name} ${c.sub_code ?? ''} ${c.group_note ?? ''} ${c.teacher ?? ''} ${centerName(c.center_id)}`, q)));
}

export function courseTotals(rows: CourseState[]) {
  const sum = (k: 'enrolled' | 'graduates') => rows.reduce((n, c) => n + c[k], 0);
  return { courses: rows.length, enrolled: sum('enrolled'), graduates: sum('graduates') };
}
