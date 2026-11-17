// صفوف استيراد أعمال الطلاب وحضور المعلمين: تحويل ما في الملف إلى صيغة RPC (نقي وقابل للاختبار).
// التحقق الكامل (الطالب والحلقة والجدولة والتواريخ والتكرار) يجري في قاعدة البيانات؛ هنا الشكل فقط.
import { pagesToQuarters } from '@/lib/quarters';

export type WorkImportKind = 'student_work' | 'teacher_attendance' | 'monthly_summary' | 'circle_dates';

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
const MONTH_RE = /^\d{4}-(0[1-9]|1[0-2])$/;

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
    } else if (kind === 'circle_dates') {
      // تاريخا البداية والنهاية المتوقعة للحلقة أو الدورة (D112)؛ يكفي أحدهما
      const [circle, start, end, teacher] = c;
      if (!circle) msgs.push('اسم الحلقة أو الدورة مطلوب');
      if (!start && !end) msgs.push('اكتب تاريخ البداية أو النهاية');
      if (start && !validDate(start)) msgs.push('تاريخ البداية بصيغة YYYY-MM-DD');
      if (end && !validDate(end)) msgs.push('تاريخ النهاية بصيغة YYYY-MM-DD');
      if (start && end && validDate(start) && validDate(end) && end < start) msgs.push('النهاية قبل البداية');
      if (!msgs.length) rows.push({ row: r.rowNumber, circle, start_date: start || null, end_date: end || null, teacher: teacher || null });
    } else if (kind === 'monthly_summary') {
      // ملخص التقرير الشهري (D108): الحلقة، والشهر YYYY-MM، والدروس المنجزة، وعدد اللقاءات (أحدهما على الأقل)
      const [circle, rawMonth, lessons, meetings] = c;
      // Excel قد يحوّل «2026-04» إلى تاريخ: يُقبل أول الشهر أيضاً
      const month = rawMonth && DATE_RE.test(rawMonth) ? rawMonth.slice(0, 7) : rawMonth;
      if (!circle) msgs.push('اسم الحلقة مطلوب');
      if (!month || !MONTH_RE.test(month) || Number.isNaN(Date.parse(`${month}-01`))) msgs.push('الشهر بصيغة YYYY-MM مثل 2026-04');
      if (!lessons && !meetings) msgs.push('اكتب الدروس المنجزة أو عدد اللقاءات');
      if (lessons && lessons.length > 1000) msgs.push('الدروس المنجزة أطول من 1000 حرف');
      const n = meetings ? Number(meetings.replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x660))) : null;
      if (meetings && (n === null || !Number.isInteger(n) || n < 0 || n > 31)) msgs.push('عدد اللقاءات رقم صحيح من 0 إلى 31');
      if (!msgs.length) rows.push({ row: r.rowNumber, circle, period: `${month}-01`, lessons_done: lessons || null, meetings_count: n });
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
