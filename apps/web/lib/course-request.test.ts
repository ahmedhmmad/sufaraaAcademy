import { describe, expect, it } from 'vitest';
import { courseRequestArgs, timeRange, type CourseRequestInput, courseRequestBlock, sentAt } from './course-request';

const base: CourseRequestInput = {
  center: 'c1', program: 'p1', name: ' تجويد الفجر ', students: '15', start_date: '2027-01-01', end_date: '2027-03-01',
  weekdays: [3, 1, 3], start_time: '16:00', end_time: '18:00', gender: 'mixed', delivery_mode: 'in_person', location: '', meeting_link: '',
};

describe('courseRequestArgs', () => {
  it('يبني المعاملات مرتبة بلا تكرار', () => {
    const r = courseRequestArgs(base, 'op');
    expect(r.ok && r.args).toMatchObject({ p_name: 'تجويد الفجر', p_expected_students: 15, p_weekdays: [1, 3], p_client_op_id: 'op', p_id: null });
  });
  it('إعادة الإرسال تحمل معرّف الطلب لا مفتاح التكرار', () => {
    const r = courseRequestArgs(base, 'op', 'req');
    expect(r.ok && r.args).toMatchObject({ p_id: 'req', p_client_op_id: null });
  });
  it('يذكر الحقول الخاطئة', () => {
    const r = courseRequestArgs({ ...base, students: '0', end_date: '2026-01-01', weekdays: [], end_time: '15:00' }, 'op');
    expect(r).toEqual({ ok: false, fields: ['عدد الطلاب', 'تاريخ النهاية', 'أيام الدورة', 'إلى الساعة'] });
  });
  it('الوقت بصيغة «من … إلى»', () => expect(timeRange('16:00:00', '18:00:00')).toBe('من 16:00 إلى 18:00'));
});

describe('سبب تعذّر طلب الدورة', () => {
  const center = (programs: number, supervisor: boolean) => ({
    id: 'c', name: 'م', has_supervisor: supervisor,
    programs: Array.from({ length: programs }, () => ({ id: 'p', name: 'ب', gender: null, capacity: null, delivery_mode: null })),
  });
  it('مركز صالح: لا سبب', () => {
    expect(courseRequestBlock([center(1, true)])).toBeNull();
  });
  it('بلا برنامج: يُحال إلى من يملك السماح به، لا مشرف المركز', () => {
    expect(courseRequestBlock([center(0, true)])).toBe('لم يُسمح لمركزك بأي برنامج دورة بعد. راجع إدارة الأكاديمية أو قسم الدورات.');
  });
  it('بلا مشرف', () => {
    expect(courseRequestBlock([center(1, false)])).toBe('ليس لمركزك مشرف يعتمد الطلب. راجع إدارة الأكاديمية لتعيين مشرف.');
  });
});

describe('تاريخ إرسال الطلب', () => {
  it('باليوم والساعة بتوقيت القاهرة، ليتميّز طلبان في يوم واحد', () => {
    expect(sentAt('2026-12-24T21:21:04.680267+00:00')).toBe('24 ديسمبر، الساعة 23:21');
    expect(sentAt('2026-12-24T22:05:00+00:00')).toBe('25 ديسمبر، الساعة 00:05');
  });
});
