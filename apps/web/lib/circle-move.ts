// نقل حلقة تحفيظ إلى مركز آخر (spec/90): أنواع ردّ circle_center_transfer_info، والافتراضيات، ومعاملات التنفيذ.

export interface MoveLink {
  id: string;
  name: string;
  center: string;
  at: string;
}

export interface MovePreview {
  teacher: { id: string; name: string; in_target: boolean; in_source: boolean; is_supervisor: boolean; releases: string[] } | null;
  teachers: { id: string; name: string }[];
  students: { id: string; name: string; active: boolean; others: string[] }[];
  name_taken: boolean;
  exams: number;
  activities: number;
  transfer_requests: number;
}

export interface MoveInfo {
  from: MoveLink | null;
  to: MoveLink | null;
  can: boolean;
  centers: { id: string; name: string }[];
  preview?: MovePreview;
}

/** خيارات المعلم: معلمو المركز الجديد، ومعلم الحلقة أولاً (ولو كان ما زال في المركز القديم فيُنقل معها). */
export function teacherChoices(p: MovePreview): { id: string; name: string; moves: boolean }[] {
  const list = p.teachers.map((t) => ({ ...t, moves: false }));
  const t = p.teacher;
  if (!t) return list;
  if (t.in_target) return [{ id: t.id, name: t.name, moves: false }, ...list.filter((x) => x.id !== t.id)];
  if (t.in_source) return [{ id: t.id, name: t.name, moves: true }, ...list];
  return list;
}

/** المعلم المختار سلفاً: معلم الحلقة إن أمكن إسناده، وإلا لا اختيار. */
export function defaultTeacher(p: MovePreview): string {
  const t = p.teacher;
  return t && (t.in_target || (t.in_source && !t.is_supervisor)) ? t.id : '';
}

/** الطلاب الذين سيُنقلون افتراضياً: كل النشطين (غير النشط يبقى في الحلقة القديمة). */
export function defaultSelected(p: MovePreview): string[] {
  return p.students.filter((s) => s.active).map((s) => s.id);
}

/** معاملات transfer_circle_to_center: المستثنون هم النشطون غير المحددين. */
export function moveArgs(circleId: string, toCenter: string, teacher: string, p: MovePreview, selected: Set<string>, name: string, originalName: string) {
  const exclude = p.students.filter((s) => s.active && !selected.has(s.id)).map((s) => s.id);
  const n = name.trim();
  return {
    p_circle: circleId,
    p_to_center: toCenter,
    p_teacher: teacher || null,
    p_exclude: exclude.length ? exclude : null,
    p_name: n && n !== originalName ? n : null,
  };
}
