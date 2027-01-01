import { describe, expect, it } from 'vitest';
import { attendancePct, buildCenterRows, centerFiltersFrom, centersHref, coursesWord, filterCenters, hifzWord, matchesNeed, NO_CENTER_FILTERS, nothingRecorded, periodRange, sortCenters, statsMap } from './centers-directory';

const c = (id: string, name: string, extra: object = {}) => ({ id, name, code: id.toUpperCase(), country_code: 'PS', currency: 'ILS', active: true, is_online: false, ...extra });
const rows = buildCenterRows({
  centers: [c('a', 'مركز الإسراء'), c('b', 'مركز النور', { country_code: 'EG', is_online: true }), c('d', 'مركز البيان', { active: false })],
  hifz: [{ id: 'h1', center_id: 'a' }, { id: 'h2', center_id: 'a' }, { id: 'h3', center_id: 'b' }],
  courses: [
    { circle_id: 'k1', center_id: 'a', state: 'running' },
    { circle_id: 'k2', center_id: 'a', state: 'running' },
    { circle_id: 'k3', center_id: 'a', state: 'finished' },
    { circle_id: 'k4', center_id: 'b', state: 'stopped' },
  ],
  enrollments: [
    { circle_id: 'h1', student_id: 's1' }, { circle_id: 'h2', student_id: 's2' },
    { circle_id: 'k1', student_id: 's1' }, { circle_id: 'k2', student_id: 's1' },
    { circle_id: 'k3', student_id: 's9' }, { circle_id: 'k4', student_id: 's8' }, { circle_id: 'h3', student_id: 's3' },
  ],
  members: [
    { center_id: 'a', role: 'center_supervisor', amir_group_id: null, profiles: { full_name: 'أحمد السالمي' } },
    { center_id: 'a', role: 'teacher', amir_group_id: null, profiles: { full_name: 'عمر' } },
    { center_id: 'b', role: 'center_supervisor', amir_group_id: 'g', profiles: { full_name: 'الأمير' } },
  ],
  canAssign: (id) => id === 'b',
});
const row = (id: string) => rows.find((r) => r.id === id)!;
const st = (id: string, att_total: number, att_present: number, new_quarters = 0) => ({ id, att_total, att_present, new_quarters, review_quarters: 0, exams: 0, results: 0, passed: 0 });
const stats = statsMap({ centers: [st('a', 10, 9, 40), st('b', 0, 0)] });
const none = { ...NO_CENTER_FILTERS, period: 'current' as const };
const ids = (f: object) => filterCenters(rows, { ...none, ...f }, stats).map((r) => r.id);

describe('صفحة المراكز (spec/139)', () => {
  it('طلاب النوعين منفصلان، والطالب مرة في النوع، والدورات هي القائمة وحدها', () => {
    expect(row('a')).toMatchObject({ hifz: 2, hifzStudents: 2, courses: 2, courseStudents: 1, staff: 2 });
    expect(row('b')).toMatchObject({ hifz: 1, hifzStudents: 1, courses: 0, courseStudents: 0, canAssign: true });
  });
  it('الأمير ليس مشرف المركز', () => {
    expect([row('a').supervisor, row('b').supervisor]).toEqual(['أحمد السالمي', '']);
  });
  it('التنبيهات لا تعدّ الموقوف ولا من لا تظهر أرقامه', () => {
    expect(rows.filter((r) => matchesNeed(r, 'supervisor', stats)).map((r) => r.id)).toEqual(['b']);
    expect(rows.filter((r) => matchesNeed(r, 'attendance', stats)).map((r) => r.id)).toEqual(['b']);
    expect(rows.some((r) => matchesNeed(r, 'attendance', {}))).toBe(false);
  });
  it('أول الشهر: لا رصد في أي مركز', () => {
    expect(nothingRecorded(rows, stats)).toBe(false);
    expect(nothingRecorded(rows, statsMap({ centers: [st('a', 0, 0), st('b', 0, 0)] }))).toBe(true);
    expect(nothingRecorded(rows, {})).toBe(false);
  });
  it('البحث بالاسم أو المشرف، والتصفية', () => {
    expect(ids({ q: 'الاسراء' })).toEqual(['a']);
    expect(ids({ q: 'السالمي' })).toEqual(['a']);
    expect(ids({ country: 'EG' })).toEqual(['b']);
    expect(ids({ type: 'online' })).toEqual(['b']);
    expect(ids({ status: 'stopped' })).toEqual(['d']);
  });
  it('الترتيب: الموقوف آخراً، وما لم يُرصد بعد المرصود في الاتجاهين', () => {
    const order = (k: Parameters<typeof sortCenters>[1], desc: boolean) => sortCenters(rows, k, desc, stats).map((r) => r.id);
    expect(order('name', false)).toEqual(['a', 'b', 'd']);
    expect(order('attendance', true)).toEqual(['a', 'b', 'd']);
    expect(order('attendance', false)).toEqual(['a', 'b', 'd']);
    expect(order('hifz', false)).toEqual(['b', 'a', 'd']);
  });
  it('المرشحات في الرابط ذهاباً وعودة، والمجهول يُهمل', () => {
    const f = { q: 'نور', country: 'EG', type: 'online', status: 'active', need: 'supervisor', period: 'previous' as const };
    expect(centerFiltersFrom(Object.fromEntries(new URL(centersHref(f), 'http://x').searchParams))).toEqual(f);
    expect(centersHref(none)).toBe('/centers');
    expect(centerFiltersFrom({ type: 'x', need: 'y', period: 'z' })).toEqual(none);
  });
  it('حدود الفترة، ومنها يناير', () => {
    expect(periodRange('current', '2027-01-15')).toEqual({ from: '2027-01-01', to: '2027-01-15' });
    expect(periodRange('previous', '2027-01-15')).toEqual({ from: '2026-12-01', to: '2026-12-31' });
    expect(periodRange('previous', '2028-03-31')).toEqual({ from: '2028-02-01', to: '2028-02-29' });
  });
  it('النسبة والعدد بالعربية', () => {
    expect([attendancePct(stats.a), attendancePct(stats.b), attendancePct(undefined)]).toEqual([90, null, null]);
    expect([hifzWord(1), hifzWord(2), hifzWord(6), coursesWord(19)]).toEqual(['حلقة واحدة', 'حلقتان', '6 حلقات', '19 دورة']);
  });
});
