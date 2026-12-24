// spec/125: نموذج «إضافة دورة جديدة» لمعلم الدورات ← معاملات submit_course_request، مع التحقق قبل الإرسال.

export interface CourseRequestCenter {
  id: string;
  name: string;
  has_supervisor: boolean;
  programs: { id: string; name: string; gender: string | null; capacity: number | null; delivery_mode: string | null }[];
}

/** مركز يصلح للطلب: له برنامج دورة مسموح ومشرف يعتمد */
export const usableCenters = (centers: CourseRequestCenter[]) => centers.filter((c) => c.has_supervisor && c.programs.length > 0);

/** سبب تعذّر الطلب إن لم يصلح أي مركز. السماح بالبرامج ليس لمشرف المركز، فلا يُحال إليه. */
export function courseRequestBlock(centers: CourseRequestCenter[]): string | null {
  if (usableCenters(centers).length) return null;
  return centers.some((c) => c.programs.length)
    ? 'ليس لمركزك مشرف يعتمد الطلب. راجع إدارة الأكاديمية لتعيين مشرف.'
    : 'لم يُسمح لمركزك بأي برنامج دورة بعد. راجع إدارة الأكاديمية أو قسم الدورات.';
}

export interface CourseRequestInput {
  center: string;
  program: string;
  name: string;
  students: string;
  start_date: string;
  end_date: string;
  weekdays: number[]; // 1..7
  start_time: string;
  end_time: string;
  gender: string;
  delivery_mode: string;
  location: string;
  meeting_link: string;
}

export interface CourseRequest {
  id: string;
  center_id: string;
  center: string;
  program_id: string;
  program: string;
  teacher: string;
  teacher_id: string;
  name: string;
  expected_students: number;
  start_date: string;
  end_date: string;
  weekdays: number[];
  start_time: string;
  end_time: string;
  gender: string;
  delivery_mode: string;
  location: string | null;
  meeting_link: string | null;
  status: 'pending' | 'returned' | 'rejected' | 'approved' | 'cancelled';
  circle_id: string | null;
  created_at: string;
  workflow: {
    id: string;
    status: string;
    step_no: number;
    version: number;
    step_name: string | null;
    can_act: boolean;
    actions: { action: string; comment: string | null; at: string; actor: string }[];
  } | null;
}

export const REQUEST_STATUS: Record<CourseRequest['status'], { label: string; tone: 'info' | 'amber' | 'red' | 'green' | 'gray' }> = {
  pending: { label: 'بانتظار الاعتماد', tone: 'info' },
  returned: { label: 'معاد للتعديل', tone: 'amber' },
  rejected: { label: 'مرفوض', tone: 'red' },
  approved: { label: 'معتمد', tone: 'green' },
  cancelled: { label: 'ملغى', tone: 'gray' },
};

/** يعيد المعاملات، أو قائمة الحقول الناقصة أو الخاطئة (بأسمائها العربية). */
export function courseRequestArgs(
  f: CourseRequestInput,
  opId: string,
  requestId?: string,
): { ok: true; args: Record<string, unknown> } | { ok: false; fields: string[] } {
  const bad: string[] = [];
  const students = Number(f.students);
  if (!f.center) bad.push('المركز');
  if (!f.program) bad.push('اسم الدورة');
  if (f.name.trim().length === 1) bad.push('اسم الدورة في المركز');
  if (!(Number.isInteger(students) && students >= 1 && students <= 500)) bad.push('عدد الطلاب');
  if (!f.start_date) bad.push('تاريخ البداية');
  if (!f.end_date || (f.start_date && f.end_date < f.start_date)) bad.push('تاريخ النهاية');
  if (!f.weekdays.length) bad.push('أيام الدورة');
  if (!f.start_time) bad.push('من الساعة');
  if (!f.end_time || (f.start_time && f.end_time <= f.start_time)) bad.push('إلى الساعة');
  const link = f.meeting_link.trim();
  if (link && !/^https?:\/\/\S+$/i.test(link)) bad.push('رابط اللقاء');
  if (bad.length) return { ok: false, fields: bad };
  return {
    ok: true,
    args: {
      p_id: requestId ?? null,
      p_center: f.center,
      p_program: f.program,
      p_name: f.name.trim() || null,
      p_expected_students: students,
      p_start_date: f.start_date,
      p_end_date: f.end_date,
      p_weekdays: [...new Set(f.weekdays)].sort((a, b) => a - b),
      p_start_time: f.start_time,
      p_end_time: f.end_time,
      p_gender: f.gender,
      p_delivery_mode: f.delivery_mode,
      p_location: f.location.trim() || null,
      p_meeting_link: link || null,
      p_client_op_id: requestId ? null : opId,
    },
  };
}

/** وقت الإرسال بتوقيت القاهرة: «24 ديسمبر، الساعة 23:21» */
export function sentAt(iso: string): string {
  const d = new Date(iso);
  const day = d.toLocaleDateString('ar-EG-u-nu-latn', { day: 'numeric', month: 'long', timeZone: 'Africa/Cairo' });
  const time = d.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit', hourCycle: 'h23', timeZone: 'Africa/Cairo' });
  return `${day}، الساعة ${time}`;
}

/** في سطر عربي: «من 16:00 إلى 18:00» (CLAUDE.md) */
export const timeRange = (start: string, end: string) => `من ${start.slice(0, 5)} إلى ${end.slice(0, 5)}`;
