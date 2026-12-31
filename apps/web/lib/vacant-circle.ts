/** D303 م-4: حلقة أو دورة قائمة فيها طلاب وبلا معلم رئيسي (قاعدة private.vacant_circle_students نفسها) */
export const lacksTeacher = (c: { active: boolean; finished?: boolean; students: number; teacher: string | null | undefined }): boolean =>
  c.active && !c.finished && c.students > 0 && !c.teacher;

/** حلقة سابقة للمعلم في مركزه (teacher_vacant_circles) */
export interface VacantCircle { id: string; name: string; group_note: string | null; center_id: string; students: number; ended_on: string; requested: boolean }
