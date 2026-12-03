'use client';

import { createContext, useContext, useState } from 'react';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** أسبوع الرصد (spec/101، D245): يُمرَّر للوحة التسجيل حين تكون الحلقة أسبوعية، ولا قيمة له في الرصد اليومي. */
export interface WeekInfo {
  start: string;
  end: string;
  last_week_end: string | null;
  scheduled_days: number;
}
export interface WeeklyRecord {
  days_present: number;
  days_absent: number;
  note: string | null;
  version: number;
}

export const WeekContext = createContext<WeekInfo | null>(null);
export const useWeek = () => useContext(WeekContext);

const fmt = (d: string) => new Date(`${d}T12:00:00Z`).toLocaleDateString('ar-EG', { day: 'numeric', month: 'long', timeZone: 'UTC' });
/** «من 1 ديسمبر إلى 7 ديسمبر» (لا شرطة: تنقلب في السطر العربي) */
export const weekLabel = (w: { start: string; end: string }) => `من ${fmt(w.start)} إلى ${fmt(w.end)}`;

/** حضور الطالب في الأسبوع: عدد أيام الحضور وعدد أيام الغياب (مجموعهما ≤ أيام الحلقة في الأسبوع). */
export function WeeklyAttendanceBox({
  circleId,
  week,
  studentId,
  studentName,
  record,
  disabled,
}: {
  circleId: string;
  week: WeekInfo;
  studentId: string;
  studentName: string;
  record: WeeklyRecord | null | undefined;
  disabled: boolean;
}) {
  const max = week.scheduled_days || 7;
  const [present, setPresent] = useState(String(record?.days_present ?? max));
  const [absent, setAbsent] = useState(String(record?.days_absent ?? 0));
  const { busy, error, done, ready, run } = useAction();
  const p = Number(present);
  const a = Number(absent);
  const invalid = !Number.isInteger(p) || !Number.isInteger(a) || p < 0 || a < 0 || p + a > max;
  const input = 'h-11 w-full rounded-xl border-[1.5px] border-line bg-white px-3 text-center text-lg font-bold text-navy tabular-nums focus:border-gold focus:outline-none';
  return (
    <form
      className="space-y-2 rounded-xl border border-gold/40 bg-gold-soft p-3"
      onSubmit={(e) => {
        e.preventDefault();
        if (invalid) return;
        void run(
          () =>
            rpc('record_weekly_attendance', {
              p_circle: circleId,
              p_week_end: week.end,
              p_items: [{ student_id: studentId, days_present: p, days_absent: a, ...(record ? { base_version: record.version } : {}) }],
            }),
          { success: `سُجّل حضور ${studentName} للأسبوع ✓` },
        );
      }}
    >
      <p className="text-sm font-bold text-navy">حضور الأسبوع <span className="text-xs font-normal text-ink-muted">({weekLabel(week)}، أيام الحلقة {max})</span></p>
      <div className="grid grid-cols-[1fr_1fr_auto] items-end gap-2">
        <label className="text-xs font-bold text-gold-700">
          أيام الحضور
          <input type="number" min={0} max={max} inputMode="numeric" dir="ltr" value={present} disabled={disabled} onChange={(e) => setPresent(e.target.value)} className={`${input} mt-1`} />
        </label>
        <label className="text-xs font-bold text-gold-700">
          أيام الغياب
          <input type="number" min={0} max={max} inputMode="numeric" dir="ltr" value={absent} disabled={disabled} onChange={(e) => setAbsent(e.target.value)} className={`${input} mt-1`} />
        </label>
        <button type="submit" disabled={busy || !ready || disabled || invalid} className="h-11 rounded-xl bg-gold-gradient px-4 text-sm font-bold text-navy-900 disabled:opacity-60">
          {record ? 'تعديل' : 'حفظ'}
        </button>
      </div>
      {invalid ? <p role="alert" className="text-xs text-bad-fg">مجموع الحضور والغياب لا يتجاوز {max} أيام.</p> : null}
      {error ? <p role="alert" className="text-xs text-bad-fg">{error}</p> : done ? <p role="status" className="text-xs font-bold text-ok-fg">{done}</p> : null}
    </form>
  );
}
