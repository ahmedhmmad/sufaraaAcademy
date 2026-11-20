// كشف حضور المعلمين الشهري (D137): تحميل مشترك بين الصفحة وتصدير Excel ونسخة PDF، فلا تختلف أرقامها.
// المدير (teacher_attendance.read) يرى كشف نطاقه بالمركز والقسم؛ والمعلم يرى سجله هو فقط.
import type { SupabaseClient } from '@supabase/supabase-js';
import { daysOfMonth, monthOf, pct, type MonthInfo } from '@/app/(app)/attendance/parts';
import { can, isAttendanceManager, sectionTypeOf, type MeFull } from '@/lib/me';
import { UUID_RE } from '@/lib/uuid';

export interface RegisterTeacher {
  user_id: string;
  name: string;
  center_id: string;
  center_name: string;
  cells: Record<string, string>;
}

export interface RegisterRow extends RegisterTeacher {
  due: number;
  present: number;
  absent: number;
  unrecorded: number;
  decided: number;
}

export interface TeacherRegister {
  manager: boolean;
  month: MonthInfo;
  days: string[];
  type: 'hifz' | 'course' | null;
  locked: 'hifz' | 'course' | null;
  centerId: string | null;
  centerName: string | null;
  centers: { id: string; name: string }[];
  rows: RegisterRow[];
  overall: number | null;
}

/** null = لا يحق له رؤية الكشف */
export async function loadTeacherRegister(
  supabase: SupabaseClient,
  me: MeFull,
  sp: { center?: string; type?: string; m?: string },
): Promise<TeacherRegister | null> {
  const isTeacher = me.memberships.some((m) => m.role === 'teacher');
  const manager = isAttendanceManager(me);
  if (!manager && !isTeacher) return null;
  if (manager && !can(me, 'teacher_attendance.read')) return null;

  const month = monthOf(sp.m);
  const days = daysOfMonth(month);
  const locked = sectionTypeOf(me);
  const type = locked ?? (sp.type === 'hifz' || sp.type === 'course' ? sp.type : null);

  let teachers: RegisterTeacher[] = [];
  let centerId: string | null = null;
  let centers: { id: string; name: string }[] = [];
  if (manager) {
    const res = await supabase.from('centers').select('id, name').order('name').throwOnError();
    centers = res.data ?? [];
    centerId = sp.center && UUID_RE.test(sp.center) && centers.some((c) => c.id === sp.center) ? sp.center : null;
    const { data, error } = await supabase.rpc('teacher_attendance_register', { p_center: centerId, p_type: type, p_month: month.first });
    if (error) throw new Error(error.message);
    teachers = (data as { teachers: RegisterTeacher[] }).teachers;
  } else if (days.length) {
    // المعلم: صف واحد هو سجله هو في الشهر
    const { data, error } = await supabase.rpc('list_teacher_attendance', { p_user: me.profile.id, p_from: month.first, p_to: days[days.length - 1] });
    if (error) throw new Error(error.message);
    teachers = [{ user_id: me.profile.id, name: me.profile.full_name, center_id: '', center_name: '', cells: Object.fromEntries((data as { date: string; status: string }[]).map((r) => [r.date, r.status])) }];
  }

  const rows = teachers.map((t) => {
    const vals = days.map((d) => t.cells[d]).filter((v): v is string => !!v && v !== 'not_due');
    const c = (s: string) => vals.filter((v) => v === s).length;
    const decided = c('present') + c('excused') + c('absent') + c('unrecorded');
    return { ...t, due: vals.length, present: c('present') + c('excused'), absent: c('absent'), unrecorded: c('unrecorded'), decided };
  });
  const overall = pct(rows.reduce((n, r) => n + r.present, 0), rows.reduce((n, r) => n + r.decided, 0));
  return { manager, month, days, type, locked, centerId, centerName: centers.find((c) => c.id === centerId)?.name ?? null, centers, rows, overall };
}
