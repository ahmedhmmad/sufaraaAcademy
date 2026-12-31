import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it } from 'vitest';
import { CoursesView } from '@/components/CoursesView';
import { courseDates, courseRemaining, filterCourses, finishedFlags, graduatesWord, sortByEnd, sortCourses, ymd, type CourseRow } from './courses-table';

const mk = (p: Partial<CourseRow>): CourseRow => ({
  circle_id: 'c', center_id: 'x', name: 'دورة', sub_code: null, group_note: null, capacity: null, active: true, archived: false,
  state: 'running', stage: null, exam_date: null, graduates: 0, requested: 0, enrolled: 0, teacher: null, start_date: null, end_date: null, ...p,
});
const names: Record<string, string> = { x: 'أم الدرداء', y: 'الزهراء' };
const nameOf = (id: string) => names[id] ?? '—';
const ids = (l: CourseRow[]) => l.map((c) => c.circle_id);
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
  it('ما بقي، والملاحظات', () => {
    expect(courseRemaining(mk({}))).toBe('لم يُنشأ اختبار نهائي');
    expect(courseRemaining(mk({ stage: 'certificates', requested: 5, graduates: 18 }))).toBe('بانتظار طلب الشهادات (5 من 18)');
    expect(finishedFlags(mk({}))).toBeNull();
    expect(finishedFlags(mk({ enrolled: 1, archived: true }))).toBe('ما زال مسجَّلاً: 1 · مؤرشفة');
  });
  it('المنتهية تعرض الخريجين لا السعة، والقائمة ما بقي', () => {
    const courses = [mk({ circle_id: 'a', state: 'finished', graduates: 17, capacity: 18, start_date: '2026-08-15', end_date: '2026-11-20', exam_date: '2026-11-24' }), mk({ circle_id: 'b' })];
    const fin = renderToStaticMarkup(createElement(CoursesView, { courses, view: 'finished', hrefs, centers }));
    for (const d of ['2026/08/15', '2026/11/20', '2026/11/24']) expect(fin).toContain(d);
    expect(fin).toContain('الخريجون');
    expect(fin).not.toContain('الطلاب');
    expect(fin).toContain('/courses/a');
    expect(fin).not.toContain('/courses/b');
    expect(fin).not.toContain('الموقوفة');
    const run = renderToStaticMarkup(createElement(CoursesView, { courses, view: 'running', hrefs }));
    expect(run).toContain('لم يُنشأ اختبار نهائي');
    expect(run).not.toContain('المركز');
  });
  it('المسار: القائمة بأقرب نهاية والمنتهية بأحدثها، وبلا تاريخ آخراً', () => {
    const l = [mk({ circle_id: 'a' }), mk({ circle_id: 'b', end_date: '2027-01-20' }), mk({ circle_id: 'c', end_date: '2026-12-30' })];
    expect(ids(sortByEnd(l, 'running'))).toEqual(['c', 'b', 'a']);
    expect(ids(sortByEnd(l, 'finished'))).toEqual(['b', 'c', 'a']);
  });
  it('التاريخان من بيانات الدورة ثم من ملف الحلقة', () => {
    expect(courseDates({ start_date: '2026-01-01', plan_end_date: '2026-03-01', courses: [{ start_date: '2026-01-05', end_date: null }] })).toEqual({ start_date: '2026-01-05', end_date: '2026-03-01' });
    expect(courseDates({ start_date: null, plan_end_date: null, courses: null })).toEqual({ start_date: null, end_date: null });
    expect([ymd('2026-10-05'), ymd(null)]).toEqual(['2026/10/05', '—']);
  });
  it('تمييز عدد الخريجين', () => {
    expect([0, 1, 2, 3, 10, 11, 20, 100, 103].map(graduatesWord)).toEqual(['خريج', 'خريج', 'خريجان', 'خريجين', 'خريجين', 'خريجاً', 'خريجاً', 'خريج', 'خريجين']);
  });
  it('كل شكل يعرض التاريخين وما بقي', () => {
    const courses = [mk({ start_date: '2026-10-05', end_date: '2027-01-20', stage: 'approval' })];
    for (const initialLayout of ['ledger', 'timeline', 'cards'] as const) {
      const h = renderToStaticMarkup(createElement(CoursesView, { courses, view: 'running', hrefs, centers, initialLayout }));
      for (const t of ['2026/10/05', '2027/01/20', 'الاختبار بانتظار الاعتماد', 'أم الدرداء']) expect(h).toContain(t);
    }
  });
});
