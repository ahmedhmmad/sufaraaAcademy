import { describe, expect, it } from 'vitest';
import { openCircleArgs, type OpenCircleInput } from './teacher-open-circle';

const base: OpenCircleInput = {
  center: 'c1',
  program: '',
  name: '  حلقة الفجر ',
  gender: 'm',
  level: '',
  capacity: '',
  programs: ['hifz', 'hifz', 'tathbeet'],
  weekdays: [5, 1, 3, 1],
  delivery_mode: 'in_person',
  location: ' المسجد ',
  meeting_link: '',
};

describe('openCircleArgs (D186)', () => {
  it('يطبّع القيم: الاسم والمكان بلا مسافات، والبرامج والأيام بلا تكرار والأيام مرتبة', () => {
    const r = openCircleArgs(base, 'op');
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(r.args).toMatchObject({
      p_center: 'c1', p_name: 'حلقة الفجر', p_program: null, p_level: null, p_capacity: null,
      p_programs: ['hifz', 'tathbeet'], p_weekdays: [1, 3, 5], p_location: 'المسجد', p_meeting_link: null, p_client_op_id: 'op',
    });
  });

  it('يرفض الحقول الناقصة أو الخاطئة بأسمائها', () => {
    const r = openCircleArgs({ ...base, center: '', name: 'ح', capacity: '0', programs: [], weekdays: [0], meeting_link: 'meet' }, 'op');
    expect(r).toEqual({ ok: false, fields: ['المركز', 'اسم الحلقة', 'السعة', 'برامج الحلقة', 'أيام الحلقة', 'رابط اللقاء'] });
  });

  it('السعة رقم صحيح بين 1 و500، وبرنامج الكتالوج يُرسل إن اختير', () => {
    expect(openCircleArgs({ ...base, capacity: '501' }, 'op').ok).toBe(false);
    const r = openCircleArgs({ ...base, capacity: '25', program: 'g1', meeting_link: 'https://meet.example/x' }, 'op');
    expect(r.ok && r.args.p_capacity).toBe(25);
    expect(r.ok && r.args.p_program).toBe('g1');
  });
});
