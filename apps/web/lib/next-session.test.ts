import { describe, expect, it } from 'vitest';
import { nextSession, sessionLabel, type SessionSlot } from './next-session';

// 2026-11-22 الأحد (7)، 15:00 UTC = 17:00 في القاهرة وغزة
const NOW = new Date('2026-11-22T15:00:00Z');
const TZ = new Map([['a', 'Africa/Cairo'], ['b', 'Asia/Gaza']]);
const slot = (o: Partial<SessionSlot>): SessionSlot => ({ circle_id: 'a', weekday: 7, valid_from: '2026-01-01', valid_to: null, start_time: null, end_time: null, ...o });
const label = (slots: SessionSlot[], cancelled: { circle_id: string; work_date: string }[] = [], now = NOW) => {
  const s = nextSession(slots, cancelled, TZ, now);
  return s ? sessionLabel(s) : null;
};

describe('موعد الحلقة القادمة', () => {
  it('موعد اليوم الذي لم يبدأ', () => expect(label([slot({ start_time: '21:30:00' })])).toBe('اليوم، 9:30 مساءً'));
  it('الجاري يبقى حتى نهايته', () => expect(label([slot({ start_time: '16:00', end_time: '18:00' })])).toBe('اليوم، 4:00 مساءً'));
  it('المنتهي ينتقل إلى التالي', () => expect(label([slot({ start_time: '08:00', end_time: '10:00' }), slot({ weekday: 1, start_time: '08:15' })])).toBe('غداً، 8:15 صباحاً'));
  it('بلا وقت: اليوم كله', () => expect(label([slot({})])).toBe('اليوم'));
  it('الممتد بعد منتصف الليل', () => expect(label([slot({ start_time: '16:30', end_time: '00:30' })])).toBe('اليوم، 4:30 مساءً'));
  it('الملغى يُتخطى', () => expect(label([slot({}), slot({ weekday: 2 })], [{ circle_id: 'a', work_date: '2026-11-22' }])).toBe('الثلاثاء'));
  it('الأقرب بين حلقتين', () => expect(label([slot({ start_time: '20:00' }), slot({ circle_id: 'b', start_time: '19:00' })])).toBe('اليوم، 7:00 مساءً'));
  it('اليوم بتوقيت المركز لا بتوقيت الخادم', () => expect(label([slot({ weekday: 1 })], [], new Date('2026-11-22T22:30:00Z'))).toBe('اليوم'));
  it('خارج السريان: لا موعد', () => {
    expect(label([slot({ valid_to: '2026-11-21' })])).toBeNull();
    expect(label([])).toBeNull();
  });
});
