import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it } from 'vitest';
import { CoursesTable } from '@/components/CoursesTable';
import type { CourseState } from './course-states';
import { courseRemaining, courseTotals, filterCourses, finishedFlags, sortCourses } from './courses-table';

const mk = (p: Partial<CourseState>): CourseState => ({
  circle_id: 'c', center_id: 'x', name: 'دورة', sub_code: null, group_note: null, capacity: null, active: true, archived: false,
  state: 'running', stage: null, exam_date: null, graduates: 0, requested: 0, enrolled: 0, teacher: null, ...p,
});
const names: Record<string, string> = { x: 'أم الدرداء', y: 'الزهراء' };
const nameOf = (id: string) => names[id] ?? '—';
const ids = (l: CourseState[]) => l.map((c) => c.circle_id);
const hrefs = { running: '/r', finished: '/f', stopped: '/s' };
const centers = [{ id: 'x', name: 'أم الدرداء' }, { id: 'y', name: 'الزهراء' }];

describe('جدول الدورات (spec/136)', () => {
  it('المنتهية: الأحدث اختباراً أولاً وبلا تاريخ آخراً', () => {
    const l = [mk({ circle_id: 'a' }), mk({ circle_id: 'b', exam_date: '2026-11-08' }), mk({ circle_id: 'c', exam_date: '2026-12-15' })];
    expect(ids(sortCourses(l, 'finished', nameOf))).toEqual(['c', 'b', 'a']);
  });
  it('القائمة: بالمركز ثم الاسم', () => {
    const l = [mk({ circle_id: 'a', center_id: 'y' }), mk({ circle_id: 'b', name: 'فقه' }), mk({ circle_id: 'c', name: 'تجويد' })];
    expect(ids(sortCourses(l, 'running', nameOf))).toEqual(['a', 'c', 'b']);
  });
  it('التصفية بالمركز والبحث بالمدرب', () => {
    const l = [mk({ circle_id: 'a', teacher: 'رغد' }), mk({ circle_id: 'b', center_id: 'y', teacher: 'رغد' }), mk({ circle_id: 'c' })];
    expect(ids(filterCourses(l, 'x', 'رغد', nameOf))).toEqual(['a']);
    expect(filterCourses(l, '', ' ', nameOf)).toHaveLength(3);
  });
  it('ما بقي، والملاحظات، والمجموع', () => {
    expect(courseRemaining(mk({}))).toBe('لم يُنشأ اختبار نهائي');
    expect(courseRemaining(mk({ stage: 'certificates', requested: 5, graduates: 18 }))).toBe('بانتظار طلب الشهادات (5 من 18)');
    expect(finishedFlags(mk({}))).toBeNull();
    expect(finishedFlags(mk({ enrolled: 1, archived: true }))).toBe('ما زال مسجَّلاً: 1 · مؤرشفة');
    expect(courseTotals([mk({ enrolled: 3, graduates: 2 }), mk({ enrolled: 4 })])).toEqual({ courses: 2, enrolled: 7, graduates: 2 });
  });
  it('المنتهية تعرض الخريجين لا السعة، والقائمة ما بقي', () => {
    const courses = [mk({ circle_id: 'a', state: 'finished', graduates: 17, capacity: 18, exam_date: '2026-11-24' }), mk({ circle_id: 'b' })];
    const fin = renderToStaticMarkup(createElement(CoursesTable, { courses, view: 'finished', hrefs, centers }));
    expect(fin).toContain('24/11/2026');
    expect(fin).toContain('الخريجون');
    expect(fin).not.toContain('السعة');
    expect(fin).toContain('/courses/a');
    expect(fin).not.toContain('/courses/b');
    expect(fin).not.toContain('الموقوفة');
    const run = renderToStaticMarkup(createElement(CoursesTable, { courses, view: 'running', hrefs }));
    expect(run).toContain('لم يُنشأ اختبار نهائي');
    expect(run).not.toContain('المركز');
  });
});
