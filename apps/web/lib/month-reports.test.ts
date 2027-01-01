import { describe, expect, it } from 'vitest';
import { isComplete, lastMonth, monthlyHref, remindText, tallyCenters, type ReportState, type ReportStatus } from './month-reports';
import { groupPending, type PendingItem } from './pending-groups';
import { staffWaText } from './staff-message';

const row = (state: ReportState, circle_type: 'hifz' | 'course' = 'hifz', center = 'أ'): ReportStatus => ({
  circle_id: crypto.randomUUID(), circle: 'ح', circle_type, center_id: center, center, report_id: null, state, teacher: null,
  submitted_at: null, approved_at: null, month_ended: true, can_manage: true, reminded_at: null, reminded_whatsapp: null,
});

describe('متابعة التقارير الشهرية (spec/141)', () => {
  it('الحلقة بلا تقرير والمعادة والمسودة كلها «لم يُرسل»، والنوعان لا يُخلطان', () => {
    const t = tallyCenters([row('none'), row('returned'), row('draft'), row('submitted'), row('approved'), row('approved', 'course')]);
    expect(t).toHaveLength(2);
    expect(t[0]).toMatchObject({ type: 'hifz', unsent: 3, submitted: 1, approved: 1 });
    expect(t[1]).toMatchObject({ type: 'course', approved: 1, unsent: 0 });
  });
  it('ما لا تسجيلات له لا يمنع الاكتمال، وما لم يُعدّ يمنعه', () => {
    expect(isComplete(tallyCenters([row('approved'), row('no_records')])[0]!)).toBe(true);
    expect(isComplete(tallyCenters([row('approved'), row('none')])[0]!)).toBe(false);
    expect(isComplete(tallyCenters([row('no_records')])[0]!)).toBe(false);
  });
  it('الشهر المنتهي يعبر السنة', () => {
    expect(lastMonth(new Date('2027-01-01T05:00:00Z'))).toBe('2026-12');
    expect(lastMonth(new Date('2027-03-31T05:00:00Z'))).toBe('2027-02');
  });
  it('نتيجة التذكير لا تقول إن الواتساب وصل', () => {
    const r = remindText({ reminded: 3, whatsapp: 2, no_phone: 1, no_teacher: 0, recent: 1, done: 0 }, true);
    expect(r.ok).toBe(true);
    expect(r.text).toContain('رسائل واتساب في صف الإرسال: 2');
    expect(r.text).toContain('بلا رقم واتساب: 1');
    expect(remindText({ reminded: 0, whatsapp: 0, no_phone: 0, no_teacher: 0, recent: 1, done: 0 }, false).ok).toBe(false);
  });
  it('رسالة الواتساب: ما لم يُرسل ورابطه', () => {
    const t = staffWaText({ id: '1', phone: '+970', name: 'هدى', honorific: null, items: [{ kind: 'monthly_report_reminder', title: 'تقرير ديسمبر 2026 لـ«النور» لم يُرسل بعد للاعتماد', link: '/reports/monthly/x', center: null, exam_kind: null, total: 0, passed: 0, certificates: 1 }] }, 'https://app.example');
    expect(t).toContain('تذكير: تقرير ديسمبر 2026 لـ«النور» لم يُرسل بعد للاعتماد');
    expect(t).toContain('https://app.example/reports/monthly/x');
    expect(t).not.toContain('الشهادات');
  });
  it('بند المعلم «أرسل التقرير»، ورابط المشرف يفتح المُرسَل وحده', () => {
    const base = { type: 'draft', detail: '', since: '2027-01-01T00:00:00Z' };
    const [send] = groupPending([{ ...base, kind: 'monthly_report_send', title: 'أرسل تقرير', link: '/reports/monthly/1' } as PendingItem]);
    expect(send!.action).toBe('مراجعة وإرسال');
    const two = (period: string) => groupPending([1, 2].map((n) => ({ ...base, kind: 'monthly_report', title: 'ت', link: `/reports/monthly/${n}`, center_id: 'a', center: 'أ', period, circle_type: 'hifz' }) as PendingItem))[0]!.link;
    expect(two('2026-12')).toContain('status=submitted');
    expect(two('2026-11')).toContain('status=draft');
    expect(monthlyHref('2026-12', 'hifz', 'أ', 'unsent')).toContain('status=unsent');
  });
});
