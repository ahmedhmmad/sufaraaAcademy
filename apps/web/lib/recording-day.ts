import { AUDIT_TZ } from './audit-filters';
import { attendanceBlocked, type EnrollmentStateInfo } from './enrollment-state';

// الجلسة الواحدة لا تنقسم على يومين: من منتصف الليل حتى 4:00 فجراً يتبع الرصد يوم أمس ما لم يكتمل.
// يقابله في التطبيق apps/mobile/lib/core/recording_day.dart.
export const DAY_CUTOFF_HOUR = 4;

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

/** التاريخ والساعة بتوقيت فلسطين */
function local(now: Date): { date: string; hour: number } {
  const { year, month, day, hour } = Object.fromEntries(
    new Intl.DateTimeFormat('en-CA', { timeZone: AUDIT_TZ, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', hourCycle: 'h23' })
      .formatToParts(now)
      .map((p) => [p.type, p.value]),
  ) as Record<string, string>;
  return { date: `${year}-${month}-${day}`, hour: Number(hour) };
}

export const calendarDay = (now: Date = new Date()): string => local(now).date;

/** يوم الرصد الجاري: تاريخ اليوم، وقبل 4:00 فجراً تاريخ أمس */
export function recordingDay(now: Date = new Date()): string {
  const t = local(now);
  const date = new Date(`${t.date}T12:00:00Z`);
  if (t.hour < DAY_CUTOFF_HOUR) date.setUTCDate(date.getUTCDate() - 1);
  return date.toISOString().slice(0, 10);
}

/** بين منتصف الليل و4:00: يوم الرصد سابق ليوم التقويم في المركز */
export const isNight = (current: string, today: string) => current < today;

/** التاريخ المطلوب في الرابط. ومعه `on` (يوم الرصد حين وُضع تلقائياً) يسقط إذا بدأ يوم رصد جديد. */
export function requestedDay(date: string | undefined, on: string | undefined, current: string): string | null {
  if (!date || !DATE_RE.test(date)) return null;
  return on && on !== current ? null : date;
}

export type RecordedStudent = EnrollmentStateInfo & {
  attendance: { status: string; missed?: string[] | null; activity?: string | null } | null;
  work: { kind: string }[];
};

/** من بقي رصده: بلا حضور، أو حاضر بلا عمل ولا نشاط ولا «لم يحفظ/لم يراجع». الدورة يكفيها الحضور. */
export function unfinishedCount(students: RecordedStudent[], isCourse: boolean): number {
  return students.filter((s) => {
    if (attendanceBlocked(s)) return false;
    if (!s.attendance) return true;
    return !isCourse && s.attendance.status === 'present' && !s.attendance.activity && !s.attendance.missed?.length && !s.work.length;
  }).length;
}
