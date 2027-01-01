import { describe, expect, it } from 'vitest';
import { isNight, recordingDay, requestedDay, unfinishedCount, type RecordedStudent } from './recording-day';

// غزة شتاءً = UTC+2
const at = (s: string) => new Date(`${s}+02:00`);

describe('يوم الرصد: حتى 4:00 فجراً يتبع يوم أمس', () => {
  it('قبل منتصف الليل: اليوم نفسه', () => expect(recordingDay(at('2026-12-30T23:58:00'))).toBe('2026-12-30'));
  it('بعد منتصف الليل: يوم الجلسة', () => expect(recordingDay(at('2026-12-31T00:10:00'))).toBe('2026-12-30'));
  it('3:59 ما زال أمس', () => expect(recordingDay(at('2026-12-31T03:59:00'))).toBe('2026-12-30'));
  it('4:00 يوم جديد', () => expect(recordingDay(at('2026-12-31T04:00:00'))).toBe('2026-12-31'));
  it('رأس السنة', () => expect(recordingDay(at('2027-01-01T01:00:00'))).toBe('2026-12-31'));
  it('الليل: يوم الرصد قبل يوم التقويم', () => {
    expect(isNight('2026-12-30', '2026-12-31')).toBe(true);
    expect(isNight('2026-12-31', '2026-12-31')).toBe(false);
  });
});

describe('التاريخ في الرابط', () => {
  it('اختيار صريح يبقى دائماً', () => expect(requestedDay('2026-12-20', undefined, '2026-12-30')).toBe('2026-12-20'));
  it('تاريخ الجلسة صالح في ليلتها', () => expect(requestedDay('2026-12-30', '2026-12-30', '2026-12-30')).toBe('2026-12-30'));
  it('واختيار اليوم الجديد ليلاً يبقى', () => expect(requestedDay('2026-12-31', '2026-12-30', '2026-12-30')).toBe('2026-12-31'));
  it('ويسقط بعد 4:00 فلا يُرصد الغد على أمس', () => expect(requestedDay('2026-12-30', '2026-12-30', '2026-12-31')).toBeNull());
  it('غير صالح أو غائب', () => {
    expect(requestedDay('abc', undefined, '2026-12-30')).toBeNull();
    expect(requestedDay(undefined, undefined, '2026-12-30')).toBeNull();
  });
});

describe('من لم يكتمل رصده', () => {
  const st = (o: Partial<RecordedStudent>): RecordedStudent => ({ attendance: null, work: [], ...o });
  const present = { status: 'present' };
  it('بلا حضور، أو حاضر بلا عمل', () => expect(unfinishedCount([st({}), st({ attendance: present })], false)).toBe(2));
  it('المكتمل: عمل، أو غياب، أو نشاط، أو لم يحفظ', () =>
    expect(unfinishedCount([
      st({ attendance: present, work: [{ kind: 'reading' }] }),
      st({ attendance: { status: 'absent' } }),
      st({ attendance: { ...present, activity: 'رسم' } }),
      st({ attendance: { ...present, missed: ['review'] } }),
    ], false)).toBe(0));
  it('المتوقف والمنقطع لا يُنتظر رصدهما', () => expect(unfinishedCount([st({ attendance_state: 'paused' }), st({ attendance_state: 'lapsed' })], false)).toBe(0));
  it('الدورة: الحضور يكفي', () => expect(unfinishedCount([st({ attendance: present }), st({})], true)).toBe(1));
});
