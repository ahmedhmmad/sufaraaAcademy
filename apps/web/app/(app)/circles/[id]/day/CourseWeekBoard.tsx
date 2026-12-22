// spec/115: أسبوع الدورة في «رصد الأسبوع» و«يومي»: يحدّد الخادم الأسبوع (الأخير حتى موعد التالي، وإلا الجديد) ثم كشف طلابه.
import type { SupabaseClient } from '@supabase/supabase-js';
import { Empty, Notice } from '@/components/ui';
import { weekLabel } from '@/lib/week-label';
import { DailyReportShare } from './DailyReportShare';
import { CourseWeekForm, type CourseWeek } from './CourseWeekForm';
import type { DayStudent } from './StudentWork';

export interface CourseWeekData {
  week: CourseWeek;
  students: DayStudent[];
}

export async function loadCourseWeek(supabase: SupabaseClient, circleId: string, date: string | null): Promise<CourseWeekData> {
  const w = await supabase.rpc('get_course_week', { p_circle: circleId, p_date: date });
  if (w.error) throw new Error(w.error.message);
  const week = w.data as CourseWeek;
  const d = await supabase.rpc('list_circle_day', { p_circle: circleId, p_work_date: week.end });
  if (d.error) throw new Error(d.error.message);
  return { week, students: (d.data as { students: DayStudent[] }).students };
}

export function CourseWeekBoard({ circleId, data, center, teacher }: { circleId: string; data: CourseWeekData; center: string; teacher: string }) {
  const { week, students } = data;
  const arDate = (d: string) => new Date(`${d}T12:00:00Z`).toLocaleDateString('ar-EG', { weekday: 'long', day: 'numeric', month: 'long', timeZone: 'UTC' });
  if (!week.open) {
    return <Notice>يُفتح تسجيل الأسبوع {week.next_due ? arDate(week.next_due) : 'قريباً'}: الأيام السابقة سُجّل حضورها يومياً، فلا تُحسب مرتين.</Notice>;
  }
  if (!students.length) return <Empty>لا طلاب مسجَّلون في الدورة في هذا الأسبوع.</Empty>;
  return (
    <div className="space-y-5">
      <p className="flex flex-wrap items-center gap-x-5 gap-y-2 rounded-2xl border border-gold/40 bg-gold-soft px-4 py-3 text-sm text-ink">
        <b className="text-navy">الأسبوع {weekLabel(week)}</b>
        {week.recorded ? <span>سُجّل، ويمكن تعديله. التسجيل التالي {week.next_due ? arDate(week.next_due) : '—'}</span> : <span>لم يُسجَّل بعد</span>}
        {week.recorded ? <span className="ms-auto"><DailyReportShare circleId={circleId} date={week.end} center={center} teacher={teacher} week /></span> : null}
      </p>
      <CourseWeekForm key={`${circleId}-${week.end}`} circleId={circleId} week={week} students={students} disabled={false} />
    </div>
  );
}
