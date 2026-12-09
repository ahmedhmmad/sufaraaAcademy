// كشف الدورة بتقدير لجنة الاختبار (D168، spec/68): النوع والمساعدات المشتركة بين الشاشة وExcel وPDF.
export interface CourseSheetStudent {
  id: string;
  name: string;
  birth_date: string | null;
  birth_place: string | null;
  country?: string | null;
  phone: string | null;
  /** درجة الاختبار من 100 (spec/105) */
  theory_mark: number | null;
  exam_date: string | null;
  /** الدرجة ≥ درجة النجاح؛ null بلا درجة */
  passed: boolean | null;
  /** ما زال مسجّلاً في الدورة (النجاح ينهي التسجيل) */
  enrolled: boolean;
  /** الدرجة من اختبار «نهائي دورة» معتمد (spec/109): النجاح بحكم اللجنة */
  source_exam_id?: string | null;
  committee_grade: string | null;
  notes: string | null;
}

export interface CourseSheet {
  course: { id: string; circle_id: string; title: string; start_date: string | null; end_date: string | null; gender: 'm' | 'f' | 'mixed'; committee_notes: string | null; stopped_at: string | null; pass_mark: number };
  center: string;
  director: { name: string; gender: 'm' | 'f' | null } | null;
  teacher: { name: string; gender: 'm' | 'f' | null } | null;
  students: CourseSheetStudent[];
  committee: { title: string; name: string }[];
  can: { grade: boolean; reopen: boolean };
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

/** أعمدة جدول الكشف في الشاشة وExcel وPDF (spec/105: درجة الاختبار من 100 والنتيجة) */
export const SHEET_HEADERS = ['م', 'اسم الطالب', 'تاريخ الميلاد', 'مكان الميلاد', 'رقم الجوال', 'درجة الاختبار', 'النتيجة', 'التقدير', 'الملاحظات'];

/** ناجح أو راسب بدرجة النجاح، وفارغ بلا درجة */
export function resultLabel(s: Pick<CourseSheetStudent, 'passed'>): string {
  return s.passed === null ? '' : s.passed ? 'ناجح' : 'راسب';
}
