// صفوف استيراد أعمال الطلاب وحضور المعلمين: تحويل ما في الملف إلى صيغة RPC (نقي وقابل للاختبار).
// التحقق الكامل (الطالب والحلقة والجدولة والتواريخ والتكرار) يجري في قاعدة البيانات؛ هنا الشكل فقط.
import { pagesToQuarters } from '@/lib/quarters';

export type WorkImportKind = 'student_work' | 'teacher_attendance';

export interface RawWorkRow {
  rowNumber: number;
  cells: string[];
}

export interface RowIssue {
  rowNumber: number;
  messages: string[];
}

const KIND_CODE: Record<string, string> = { 'حفظ جديد': 'new_memorization', مراجعة: 'review', 'واجب جديد': 'new_assignment' };
const STATUS_CODE: Record<string, string> = { حاضر: 'present', غائب: 'absent', معذور: 'excused' };
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

export const WORK_KIND_LABELS = Object.keys(KIND_CODE);
export const ATTENDANCE_STATUS_LABELS = Object.keys(STATUS_CODE);

function validDate(s: string): boolean {
  return DATE_RE.test(s) && !Number.isNaN(Date.parse(s));
}

export function convertWorkRows(kind: WorkImportKind, raw: RawWorkRow[]): { rows: Record<string, unknown>[]; issues: RowIssue[] } {
  const rows: Record<string, unknown>[] = [];
  const issues: RowIssue[] = [];
  for (const r of raw) {
    const msgs: string[] = [];
    const c = r.cells.map((x) => x.trim());
    if (kind === 'student_work') {
      const [username, circle, date, kindLabel, pages, note] = c;
      if (!username) msgs.push('اسم مستخدم الطالب مطلوب');
      if (!circle) msgs.push('اسم الحلقة مطلوب');
      if (!date || !validDate(date)) msgs.push('التاريخ بصيغة YYYY-MM-DD');
      const k = kindLabel ? KIND_CODE[kindLabel] : undefined;
      if (!k) msgs.push('النوع: حفظ جديد أو مراجعة أو واجب جديد');
      const q = pages ? pagesToQuarters(pages) : null;
      if (q === null) msgs.push('المقدار بالصفحات رقم موجب، الكسور مقبولة (0.25 أو 0.5 أو 1 ...)');
      if (!msgs.length) rows.push({ row: r.rowNumber, username: username!.toLowerCase(), circle, work_date: date, kind: k, quarters: q, note: note || null });
    } else {
      const [username, date, statusLabel] = c;
      if (!username) msgs.push('اسم مستخدم المعلم مطلوب');
      if (!date || !validDate(date)) msgs.push('التاريخ بصيغة YYYY-MM-DD');
      const s = statusLabel ? STATUS_CODE[statusLabel] : undefined;
      if (!s) msgs.push('الحالة: حاضر أو غائب أو معذور');
      if (!msgs.length) rows.push({ row: r.rowNumber, username: username!.toLowerCase(), work_date: date, status: s });
    }
    if (msgs.length) issues.push({ rowNumber: r.rowNumber, messages: msgs });
  }
  return { rows, issues };
}
