import { describe, expect, it } from 'vitest';
import { buildGrid, periodFor, rangeFor, rankTeachers, toneFor, type CircleRow, type DayRow } from './recording-grid';

const day = (d: string, recorded: number, enrolled: number, no_session = false): DayRow => ({ day: d, recorded, enrolled, no_session });
const circle = (days: DayRow[], over: Partial<CircleRow> = {}): CircleRow => ({
  circle_id: 'c1', circle: 'حلقة أ', kind: 'hifz', center_id: 'k1', center: 'مركز أ', weekly: false, weekly_overdue_days: null, days, ...over,
});

describe('toneFor', () => {
  it('الألوان بحسب نسبة المسجَّلين', () => {
    expect(toneFor(12, 15, 1)).toBe('ok');
    expect(toneFor(11, 15, 1)).toBe('warn');
    expect(toneFor(0, 14, 1)).toBe('bad');
  });
  it('لا لون بلا حصة أو بلا منضمّين', () => {
    expect(toneFor(0, 0, 1)).toBe('none');
    expect(toneFor(5, 5, 0)).toBe('none');
  });
});

describe('periodFor', () => {
  it('اليومي: 7 أيام تنتهي باليوم المحدد', () => {
    const p = periodFor('day', '2026-12-06');
    expect(p.from).toBe('2026-11-30');
    expect(p.to).toBe('2026-12-06');
    expect(p.buckets).toHaveLength(7);
  });
  it('الأسبوعي: 4 نوافذ من 7 أيام', () => {
    const p = periodFor('week', '2026-12-06');
    expect(p.buckets).toHaveLength(4);
    expect(p.buckets[3]!).toMatchObject({ from: '2026-11-30', to: '2026-12-06' });
    expect(p.buckets[0]!.from).toBe('2026-11-09');
    expect(p.from).toBe('2026-11-09');
  });
  it('الشهري: 4 أشهر ميلادية والأخير حتى اليوم المحدد', () => {
    const p = periodFor('month', '2026-12-06');
    expect(p.buckets.map((b) => b.from)).toEqual(['2026-09-01', '2026-10-01', '2026-11-01', '2026-12-01']);
    expect(p.buckets[3]!.to).toBe('2026-12-06');
    expect(p.buckets[0]!.to).toBe('2026-09-30');
  });
  it('المجال الكلي لا يتجاوز 125 يوماً', () => {
    for (const m of ['day', 'week', 'month'] as const) {
      const p = periodFor(m, '2026-12-31');
      const days = (Date.parse(p.to) - Date.parse(p.from)) / 86400000 + 1;
      expect(days).toBeLessThanOrEqual(125);
    }
  });
});

describe('buildGrid', () => {
  it('الأسبوع يجمع أيام الحصص فقط', () => {
    const days = [
      day('2026-11-30', 12, 15), day('2026-12-01', 9, 15), day('2026-12-02', 0, 15, true),
      day('2026-12-03', 0, 15, true), day('2026-12-04', 0, 15, true), day('2026-12-05', 0, 15, true), day('2026-12-06', 0, 15, true),
    ];
    const g = buildGrid([circle(days)], 'week', '2026-12-06');
    const cell = g.rows[0]!.cells[3];
    expect(cell).toEqual({ recorded: 21, enrolled: 30, sessions: 2, tone: 'warn' });
  });
  it('كل الأيام بلا حصة: لا لون', () => {
    const g = buildGrid([circle([day('2026-12-06', 0, 10, true)])], 'day', '2026-12-06');
    expect(g.rows[0]!.cells[6]).toMatchObject({ sessions: 0, tone: 'none' });
  });
  it('الأسبوعية: يوم الرصد وحده حصة فلا صفر في بقية الأيام', () => {
    const days = [day('2026-12-01', 0, 8, true), day('2026-12-03', 8, 8), day('2026-12-05', 0, 8, true)];
    const g = buildGrid([circle(days, { weekly: true })], 'week', '2026-12-06');
    expect(g.rows[0]!.cells[3]).toEqual({ recorded: 8, enrolled: 8, sessions: 1, tone: 'ok' });
  });
  it('خلية الدورة تُحسب كالتحفيظ، والأيام خارج النافذة لا تدخلها', () => {
    const g = buildGrid([circle([day('2026-11-01', 5, 5), day('2026-12-02', 3, 6)], { kind: 'course' })], 'week', '2026-12-06');
    expect(g.rows[0]!.cells.map((c) => c.sessions)).toEqual([0, 0, 0, 1]);
  });
});

describe('rankTeachers', () => {
  const t = (id: string, name = id) => ({ id, name });
  const from = '2026-11-30';
  const to = '2026-12-06';
  it('يرتّب بنسبة المسجَّل إلى المنضمّين في أيام الحصص فقط', () => {
    const rows = [
      circle([day('2026-11-30', 10, 10), day('2026-12-01', 0, 10, true)], { circle_id: 'a' }),
      circle([day('2026-11-30', 5, 10), day('2026-12-01', 5, 10)], { circle_id: 'b' }),
    ];
    const r = rankTeachers(rows, { a: [t('t1', 'أحمد')], b: [t('t2', 'بكر')] }, from, to);
    expect(r.map((x) => x.name)).toEqual(['أحمد', 'بكر']);
    expect(r[0]).toMatchObject({ recorded: 10, enrolled: 10, sessions: 1, missedDays: 0, circles: 1, rank: 1 });
    expect(r[1]).toMatchObject({ recorded: 10, enrolled: 20, sessions: 2, rank: 2 });
  });
  it('معلم بأكثر من حلقة: يُجمع البسط والمقام قبل القسمة لا متوسط النسب', () => {
    const rows = [
      circle([day('2026-11-30', 1, 1)], { circle_id: 'a' }),
      circle([day('2026-11-30', 0, 9)], { circle_id: 'b' }),
    ];
    const r = rankTeachers(rows, { a: [t('t1')], b: [t('t1')] }, from, to);
    expect(r).toHaveLength(1);
    expect(r[0]).toMatchObject({ recorded: 1, enrolled: 10, circles: 2, missedDays: 1 });
  });
  it('الأيام خارج الفترة وحلقة بلا حصص أو بلا معلم لا تدخل الترتيب', () => {
    const rows = [
      circle([day('2026-11-01', 9, 9)], { circle_id: 'a' }),
      circle([day('2026-12-01', 0, 5, true)], { circle_id: 'b' }),
      circle([day('2026-12-01', 5, 5)], { circle_id: 'c' }),
    ];
    expect(rankTeachers(rows, { a: [t('t1')], b: [t('t2')] }, from, to)).toEqual([]);
  });
  it('التعادل: الأكثر تسجيلاً أولاً ثم الاسم، والمرتبة نفسها للمتعادلين تماماً', () => {
    const rows = [
      circle([day('2026-12-01', 5, 5)], { circle_id: 'a' }),
      circle([day('2026-12-01', 10, 10)], { circle_id: 'b' }),
      circle([day('2026-12-01', 10, 10)], { circle_id: 'c' }),
    ];
    const r = rankTeachers(rows, { a: [t('x', 'سعد')], b: [t('y', 'زيد')], c: [t('z', 'أمين')] }, from, to);
    expect(r.map((x) => x.name)).toEqual(['أمين', 'زيد', 'سعد']);
    expect(r.map((x) => x.rank)).toEqual([1, 1, 3]);
  });
});

describe('rangeFor', () => {
  it('الافتراضي آخر 7 أيام', () => {
    expect(rangeFor(undefined, undefined, '2026-12-14')).toEqual({ from: '2026-12-08', to: '2026-12-14', error: null });
  });
  it('فترة صالحة بين تاريخين تُحفظ كما هي', () => {
    expect(rangeFor('2026-11-01', '2026-11-30', '2026-12-14')).toEqual({ from: '2026-11-01', to: '2026-11-30', error: null });
  });
  it('من بعد إلى، أو أكثر من 125 يوماً: خطأ وفترة افتراضية', () => {
    expect(rangeFor('2026-12-10', '2026-12-01', '2026-12-14').error).toBe('order');
    expect(rangeFor('2026-01-01', '2026-12-01', '2026-12-14').error).toBe('too_long');
  });
});
