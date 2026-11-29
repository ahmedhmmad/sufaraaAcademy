import { describe, expect, it } from 'vitest';
import { defaultSelected, defaultTeacher, moveArgs, teacherChoices, type MovePreview } from './circle-move';

const base: MovePreview = {
  teacher: { id: 't1', name: 'معلم الحلقة', in_target: false, in_source: true, is_supervisor: false, releases: ['دورة'] },
  teachers: [{ id: 't2', name: 'معلم ب' }],
  students: [
    { id: 's1', name: 'أ', active: true, others: [] },
    { id: 's2', name: 'ب', active: true, others: ['دورة'] },
    { id: 's3', name: 'ج', active: false, others: [] },
  ],
  name_taken: false,
  exams: 0,
  activities: 0,
  transfer_requests: 0,
};

describe('نقل الحلقة إلى مركز آخر (spec/90)', () => {
  it('معلم الحلقة أولاً، ويُنقل معها إن كان ما زال في المركز القديم', () => {
    expect(teacherChoices(base)).toEqual([{ id: 't1', name: 'معلم الحلقة', moves: true }, { id: 't2', name: 'معلم ب', moves: false }]);
    expect(defaultTeacher(base)).toBe('t1');
  });

  it('معلم مشرفٌ للمركز القديم لا يُختار سلفاً، ومعلم بلا عضوية في المركزين لا يظهر', () => {
    expect(defaultTeacher({ ...base, teacher: { ...base.teacher!, is_supervisor: true } })).toBe('');
    expect(teacherChoices({ ...base, teacher: { ...base.teacher!, in_source: false } })).toEqual([{ id: 't2', name: 'معلم ب', moves: false }]);
  });

  it('معلم منقول سابقاً لا يتكرر', () => {
    const p = { ...base, teacher: { ...base.teacher!, id: 't2', in_target: true, in_source: false } };
    expect(teacherChoices(p).map((t) => t.id)).toEqual(['t2']);
    expect(defaultTeacher(p)).toBe('t2');
  });

  it('كل النشطين محددون، والمستثنون هم من أُلغي تحديدهم', () => {
    expect(defaultSelected(base)).toEqual(['s1', 's2']);
    expect(moveArgs('c', 'B', 't1', base, new Set(['s1', 's2']), 'حلقة', 'حلقة')).toEqual({ p_circle: 'c', p_to_center: 'B', p_teacher: 't1', p_exclude: null, p_name: null });
    expect(moveArgs('c', 'B', '', base, new Set(['s1']), ' حلقة 2 ', 'حلقة')).toEqual({ p_circle: 'c', p_to_center: 'B', p_teacher: null, p_exclude: ['s2'], p_name: 'حلقة 2' });
  });
});
