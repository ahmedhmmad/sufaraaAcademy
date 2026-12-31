// حلقات المعلم عند نقله أو إزالته من المركز وعند عودته (D303 م-3، spec/135 أ-1 وأ-2)
export interface LeavingCircle {
  id: string;
  name: string;
  group_note: string | null;
  type: string;
  kind: 'main' | 'assistant';
  students: number;
  /** تبقى بلا معلم رئيسي بخروجه */
  vacates: boolean;
  /** فيها طلاب: لا يتم النقل بلا اختيار لها */
  needs_choice: boolean;
  can_assign: boolean;
  can_move: boolean;
}
export interface ReturningCircle {
  id: string;
  name: string;
  group_note: string | null;
  type: string;
  students: number;
  ended_on: string;
  main_teacher: string | null;
  can_restore: boolean;
}
export interface StaffMovePreview {
  leaving: LeavingCircle[];
  teachers: { id: string; name: string }[];
  returning: ReturningCircle[];
}

/** «تبقى بلا معلم»: اختيار صريح يختلف عن عدم الاختيار */
export const NO_TEACHER = 'none';
/** معرّف الحلقة ← معرّف البديل أو NO_TEACHER */
export type Choices = Record<string, string>;

export const undecided = (p: StaffMovePreview, choices: Choices): LeavingCircle[] => p.leaving.filter((c) => c.needs_choice && !choices[c.id]);

export const circlesArg = (p: StaffMovePreview, choices: Choices): { circle_id: string; teacher_id: string | null }[] =>
  p.leaving.filter((c) => choices[c.id]).map((c) => ({ circle_id: c.id, teacher_id: choices[c.id] === NO_TEACHER ? null : choices[c.id]! }));

export const defaultRestore = (p: StaffMovePreview): string[] => p.returning.filter((c) => c.can_restore).map((c) => c.id);
