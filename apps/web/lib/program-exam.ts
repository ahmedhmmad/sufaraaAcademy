// اختبار البرنامج (spec/107): التقدير من حدود القالب كما يحسبه الخادم، وتجهيز المختبَرين، وملخص الإرسال.
import type { GradeBand } from './grade-bands';

const ARABIC_DIGITS = '٠١٢٣٤٥٦٧٨٩';

/** درجة من 0 إلى 100 (تقبل الأرقام العربية)، أو null إن لم تصلح */
export function parseMark(raw: string): number | null {
  const s = raw.trim().replace(/[٠-٩]/g, (d) => String(ARABIC_DIGITS.indexOf(d)));
  if (s === '' || !/^\d+(\.\d+)?$/.test(s)) return null;
  const n = Number(s);
  return n >= 0 && n <= 100 ? n : null;
}

/** يطابق private.compute_exam_result: تقريب إلى خانتين، وأعلى حد أدنى لا يتجاوز الدرجة، والنجاح عند درجة النجاح فما فوق */
export function gradeFromBands(mark: number, bands: GradeBand[], passMark: number): { total: number; grade: string; passed: boolean } {
  const total = Math.round(Math.min(Math.max(mark, 0), 100) * 100) / 100;
  const band = [...bands].filter((b) => Number(b.min) <= total).sort((a, b) => Number(b.min) - Number(a.min))[0];
  return { total, grade: band?.label ?? '', passed: total >= passMark };
}

export interface CandidateRow {
  student_id: string;
  program: string;
  next: string;
}

/** المختبَرون المختارون بحقل البرنامج التالي لكل منهم، أو رسالة الخطأ */
export function buildProgramExamCandidates(
  rows: CandidateRow[],
  picked: string[],
): { candidates: { student_id: string; next_program: string }[] } | { error: string } {
  const chosen = rows.filter((r) => picked.includes(r.student_id));
  if (!chosen.length) return { error: 'اختر طالباً واحداً على الأقل' };
  if (new Set(chosen.map((r) => r.program)).size > 1) return { error: 'يشترط أن يكون المختبَرون كلهم في البرنامج نفسه' };
  if (chosen.some((r) => !r.next)) return { error: 'حدّد البرنامج التالي لكل طالب مختار' };
  if (chosen.some((r) => r.next === r.program)) return { error: 'البرنامج التالي يختلف عن برنامج الطالب الحالي' };
  return { candidates: chosen.map((r) => ({ student_id: r.student_id, next_program: r.next })) };
}

export function submissionSummary(rows: { name: string; result: { passed: boolean } | null }[]) {
  return {
    passed: rows.filter((r) => r.result?.passed).map((r) => r.name),
    failed: rows.filter((r) => r.result && !r.result.passed).map((r) => r.name),
    missing: rows.filter((r) => !r.result).map((r) => r.name),
  };
}
