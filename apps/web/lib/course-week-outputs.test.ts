import { describe, expect, it } from 'vitest';
import { guardianText } from './guardian-message';
import { headerFields, type CircleExport } from './reports/circle-export';

const payload = (week: object) => ({
  student: 'زياد السقا', gender: 'm', circle: 'دورة التجويد', circle_type: 'course', center: 'النور', teacher: 'أحمد',
  work_date: '2026-12-22', attendance: null, work: [],
  week: { start: '2026-12-16', end: '2026-12-22', days_present: 1, days_absent: 1, lessons: 'المدود\nالقلقلة', surah: 'البقرة', note: null, ...week },
}) as unknown as Parameters<typeof guardianText>[0];

describe('رسالة أسبوع الدورة لولي الأمر (spec/115)', () => {
  it('تحمل الأسبوع والحضور الجزئي والدروس والسورة', () => {
    const t = guardianText(payload({}));
    expect(t).toContain('الأسبوع: من 2026/12/16 إلى 2026/12/22');
    expect(t).toContain('جزئي');
    expect(t).toContain('الدروس المنجزة: المدود، القلقلة');
    expect(t).toContain('سورة الدورة الحالية: البقرة');
  });
  it('دورة بلا سورة لا يظهر فيها سطر السورة', () => {
    expect(guardianText(payload({ surah: null }))).not.toContain('سورة الدورة');
  });
});

describe('ترويسة كشف الشهر من أسابيع الدورة (spec/115)', () => {
  const week = (lessons: string) => ({ start: '2026-12-16', end: '2026-12-22', lessons, sessions_count: 2, surah: null });
  const doc = (extra: object) => ({
    circle: { name: 'دورة', type: 'course' }, center: { name: 'النور' }, period: '2026-12-01', teacher: null, report: null,
    time: null, working_days: 14, rows: [], suggested_meetings: 4, weeks: [week('المدود'), week('القلقلة')], ...extra,
  }) as unknown as CircleExport;
  const values = (d: CircleExport) => { const h = headerFields(d); return [...h.right, ...h.left].map((f) => f.value); };

  it('تؤخذ الدروس واللقاءات من الأسابيع إن لم يُدخل ملخص الشهر', () => {
    const v = values(doc({}));
    expect(v).toContain('المدود، القلقلة');
    expect(v.map(String)).toContain('4');
  });
  it('وما أدخله المعلم في ملخص الشهر مقدَّم عليها', () => {
    const v = values(doc({ report: { id: 'r', status: 'draft', approved_at: null, lessons_done: 'ملخص يدوي', meetings_count: 7 } }));
    expect(v).toContain('ملخص يدوي');
    expect(v.map(String)).toContain('7');
    expect(v).not.toContain('المدود، القلقلة');
  });
});
