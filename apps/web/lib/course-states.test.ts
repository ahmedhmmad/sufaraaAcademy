import { describe, expect, it } from 'vitest';
import { courseNote, courseView, graduatesSubtitle, splitCourses, type CourseState, type GraduateRow } from './course-states';

const mk = (p: Partial<CourseState>): CourseState => ({
  circle_id: 'c', center_id: 'x', name: 'دورة', sub_code: null, group_note: null, capacity: null, active: true, archived: false,
  state: 'running', stage: null, exam_date: null, graduates: 0, requested: 0, enrolled: 0, teacher: null, ...p,
});

describe('الدورات القائمة والمنتهية (spec/116)', () => {
  it('كل دورة في قسم واحد', () => {
    const s = splitCourses([mk({}), mk({ state: 'finished' }), mk({ state: 'stopped' }), mk({})]);
    expect([s.running.length, s.finished.length, s.stopped.length]).toEqual([2, 1, 1]);
  });
  it('العرض الافتراضي القائمة', () => {
    expect([courseView(undefined), courseView('x'), courseView('finished')]).toEqual(['running', 'running', 'finished']);
  });
  it('سطر الحالة', () => {
    expect(courseNote(mk({}))).toBeNull();
    expect(courseNote(mk({ stage: 'certificates', graduates: 12, requested: 3 }))).toBe('بانتظار طلب الشهادات (3 من 12)');
    expect(courseNote(mk({ state: 'finished', exam_date: '2026-06-01', graduates: 12, enrolled: 2, archived: true })))
      .toBe('الاختبار 2026-06-01 · الخريجون: 12 · ما زال مسجَّلاً: 2 · مؤرشفة');
  });
});

it('الخريجون (spec/123): عنوان القسم يفرّق الناجح عمّن انتهى تسجيله أو نُقل', () => {
  const g = (outcome: GraduateRow['outcome']) => ({ outcome }) as GraduateRow;
  expect(graduatesSubtitle([g('passed'), g('passed'), g('transferred')])).toBe('ناجح: 2 · منقول: 1');
  expect(graduatesSubtitle([g('ended')])).toBe('انتهى تسجيله: 1');
});
