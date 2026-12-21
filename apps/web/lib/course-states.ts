// الدورات القائمة والمنتهية (spec/116): الحالة تشتقها القاعدة (course_states) وهنا التقسيم والعناوين فقط.
export type CourseView = 'running' | 'finished' | 'stopped';
export type CourseStage = 'exam' | 'approval' | 'certificates' | 'no_graduates';

export interface CourseState {
  circle_id: string;
  center_id: string;
  name: string;
  sub_code: string | null;
  group_note: string | null;
  capacity: number | null;
  active: boolean;
  archived: boolean;
  state: CourseView;
  stage: CourseStage | null;
  exam_date: string | null;
  graduates: number;
  requested: number;
  enrolled: number;
  teacher: string | null;
}

export const COURSE_VIEW_TITLE: Record<CourseView, string> = {
  running: 'الدورات القائمة',
  finished: 'الدورات المنتهية',
  stopped: 'الدورات الموقوفة',
};

export const courseView = (v: string | undefined): CourseView => (v === 'finished' || v === 'stopped' ? v : 'running');

export function splitCourses(rows: CourseState[]): Record<CourseView, CourseState[]> {
  const out: Record<CourseView, CourseState[]> = { running: [], finished: [], stopped: [] };
  for (const r of rows) out[r.state].push(r);
  return out;
}

/** سطر الحالة تحت اسم الدورة: ما بقي على القائمة، ونتيجة المنتهية */
export function courseNote(c: CourseState): string | null {
  if (c.state === 'finished') {
    return [
      c.exam_date ? `الاختبار ${c.exam_date}` : null,
      `الخريجون: ${c.graduates}`,
      c.enrolled ? `ما زال مسجَّلاً: ${c.enrolled}` : null,
      c.archived ? 'مؤرشفة' : null,
    ].filter(Boolean).join(' · ');
  }
  switch (c.stage) {
    case 'exam': return 'الاختبار النهائي لم يكتمل رصده';
    case 'approval': return 'الاختبار بانتظار الاعتماد';
    case 'certificates': return `بانتظار طلب الشهادات (${c.requested} من ${c.graduates})`;
    case 'no_graduates': return 'اعتُمد الاختبار ولا ناجحين فيه';
    default: return null;
  }
}
