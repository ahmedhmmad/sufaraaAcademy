// كشف الدورة بتقدير لجنة الاختبار (D168، spec/68): النوع والمساعدات المشتركة بين الشاشة وExcel وPDF.
export interface CourseSheetStudent {
  id: string;
  name: string;
  birth_date: string | null;
  birth_place: string | null;
  phone: string | null;
  theory_mark: number | null;
  committee_grade: string | null;
  notes: string | null;
}

export interface CourseSheet {
  course: { id: string; circle_id: string; title: string; start_date: string | null; end_date: string | null; gender: 'm' | 'f' | 'mixed'; committee_notes: string | null; stopped_at: string | null };
  center: string;
  director: { name: string; gender: 'm' | 'f' | null } | null;
  teacher: { name: string; gender: 'm' | 'f' | null } | null;
  students: CourseSheetStudent[];
  committee: { title: string; name: string }[];
  can: { grade: boolean };
}

/** «طلاب» أو «طالبات» حسب جنس الدورة، ومختلطة «طلاب وطالبات» */
export function studentsWord(g: 'm' | 'f' | 'mixed'): string {
  return g === 'f' ? 'طالبات' : g === 'm' ? 'طلاب' : 'طلاب وطالبات';
}

export function sheetHeading(s: Pick<CourseSheet, 'course'>, year: number): string {
  return `كشف بأسماء ${studentsWord(s.course.gender)} ${s.course.title} لعام ${year}م`;
}

/** مدير/ة، مدرس/ة: التأنيث بجنس الشخص */
export const directorTitle = (g: 'm' | 'f' | null | undefined) => (g === 'f' ? 'مديرة المركز' : 'مدير المركز');
export const teacherTitle = (g: 'm' | 'f' | null | undefined) => (g === 'f' ? 'مدرِّسة الدورة' : 'مدرِّس الدورة');

/** الجوال بصيغة 00… لا +… (تنقلب في السطر العربي) */
export function phone00(p: string | null | undefined): string {
  if (!p) return '';
  return p.startsWith('+') ? `00${p.slice(1)}` : p;
}

/** 2026-02-25 ← 25/02/2026 (أرقام لاتينية، يوم/شهر/سنة) */
export function dmy(d: string | null | undefined): string {
  if (!d) return '';
  const [y, m, day] = d.slice(0, 10).split('-');
  return y && m && day ? `${day}/${m}/${y}` : d;
}

export const GRADE_SUGGESTIONS = ['ممتاز', 'جيد جداً', 'جيد', 'مقبول', 'راسب'];
