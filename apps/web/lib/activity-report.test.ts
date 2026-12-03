// D246 / spec/102: النشاط في التقرير اليومي ورسالة ولي الأمر والتقرير الشهري
import { describe, expect, it } from 'vitest';
import { reportRow } from './daily-report';
import { guardianMessage } from './guardian-message';
import { dayActivities } from './server/month-activities';

describe('نشاط اليوم في التقارير (D246)', () => {
  it('التقرير اليومي: حاضر (نشاط) والنشاط بدل الحفظ', () => {
    const r = reportRow({ name: 'أحمد', attendance: { status: 'present', note: null, activity: 'مسابقة' }, work: [] } as unknown as Parameters<typeof reportRow>[0]);
    expect(r.attendance).toBe('حاضر (نشاط)');
    expect(r.memorized).toBe('نشاط: مسابقة');
    expect(r.missing).toBe(false);
  });

  it('رسالة ولي الأمر: سطر النشاط بدل الحفظ والمراجعة', () => {
    const t = guardianMessage({ student: 'أحمد', circle: 'حلقة', circle_type: 'hifz', teacher: null, work_date: '2026-12-03', attendance: 'present', work: [], activity: 'رحلة' } as unknown as Parameters<typeof guardianMessage>[0]);
    expect(t).toContain('النشاط: رحلة');
    expect(t).not.toContain('الحفظ المنجز');
  });

  it('ملخص الشهر: نشاط الحلقة مرة واحدة «الحلقة كلها»، ونشاط الطالب وحده باسمه', () => {
    const acts = dayActivities(
      [{ student_id: 's1', name: 'أحمد' }, { student_id: 's2', name: 'خالد' }],
      [
        { student_id: 's1', work_date: '2026-12-01', activity: 'رحلة' },
        { student_id: 's2', work_date: '2026-12-01', activity: 'رحلة' },
        { student_id: 's1', work_date: '2026-12-02', activity: 'مسابقة' },
      ],
      [{ work_date: '2026-12-01', text: 'رحلة' }],
    );
    expect(acts.map((a) => [a.date, a.text, a.who])).toEqual([
      ['2026-12-01', 'رحلة', 'الحلقة كلها (2)'],
      ['2026-12-02', 'مسابقة', 'أحمد'],
    ]);
  });
});
