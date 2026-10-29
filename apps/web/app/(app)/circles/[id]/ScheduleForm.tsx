'use client';

import { useState, type FormEvent } from 'react';
import { btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { WEEKDAYS_ORDERED } from '@/lib/labels';
import { useAction } from '@/lib/use-action';

export type SlotTimes = Record<number, { start: string; end: string }>;

/** أيام الحلقة وأوقاتها: لكل يوم محدَّد وقت من وإلى (اختياري). منها تُحدَّد أيام استحقاق المعلم، ولا يُستنتج غياب من يوم غير مجدول. */
export function ScheduleForm({ circleId, weekdays, times }: { circleId: string; weekdays: number[]; times: SlotTimes }) {
  const { busy, error, done, ready, run } = useAction();
  const [days, setDays] = useState<number[]>(weekdays);
  const [t, setT] = useState<SlotTimes>(times);
  const toggle = (d: number) => setDays((x) => (x.includes(d) ? x.filter((y) => y !== d) : [...x, d]));
  const setTime = (d: number, k: 'start' | 'end', v: string) => setT((x) => ({ ...x, [d]: { start: x[d]?.start ?? '', end: x[d]?.end ?? '', [k]: v } }));

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const first = await run(() => rpc('set_circle_schedule', { p_circle: circleId, p_weekdays: days }), { refresh: false });
    if (first === null) return;
    const slots = days.map((d) => ({ weekday: d, start: t[d]?.start ?? '', end: t[d]?.end ?? '' }));
    await run(() => rpc('set_circle_slot_times', { p_circle: circleId, p_times: slots }), { success: 'حُفظ الجدول والأوقات' });
  }
  return (
    <form method="post" onSubmit={onSubmit} className="space-y-3">
      <fieldset className="flex flex-wrap gap-2">
        <legend className="mb-2 text-sm text-slate-600">أيام انعقاد الحلقة ({days.length} {days.length === 1 ? 'يوم' : 'أيام'} في الأسبوع)</legend>
        {WEEKDAYS_ORDERED.map(([iso, label]) => (
          <label key={iso} className="inline-flex cursor-pointer items-center gap-1.5 rounded-lg border border-slate-300 bg-white px-3 py-1.5 text-sm has-[:checked]:border-navy has-[:checked]:bg-navy has-[:checked]:text-white">
            <input type="checkbox" checked={days.includes(iso)} onChange={() => toggle(iso)} className="sr-only" />
            {label}
          </label>
        ))}
      </fieldset>
      {days.length ? (
        <div className="space-y-2">
          <div className="text-sm text-slate-600">توقيت كل يوم (من – إلى)</div>
          {WEEKDAYS_ORDERED.filter(([iso]) => days.includes(iso)).map(([iso, label]) => (
            <div key={iso} className="grid grid-cols-[5rem_1fr_1fr] items-center gap-2">
              <span className="text-sm font-bold text-primary-container">{label}</span>
              <input type="time" aria-label={`من — ${label}`} value={t[iso]?.start ?? ''} onChange={(e) => setTime(iso, 'start', e.target.value)} className={inputCls} />
              <input type="time" aria-label={`إلى — ${label}`} value={t[iso]?.end ?? ''} onChange={(e) => setTime(iso, 'end', e.target.value)} className={inputCls} />
            </div>
          ))}
        </div>
      ) : null}
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" className={btnPrimary} disabled={busy || !ready}>
          {busy ? '…' : 'حفظ الجدول'}
        </button>
        {error ? <Notice kind="error">{error}</Notice> : null}
        {done ? <Notice kind="success">{done}</Notice> : null}
      </div>
    </form>
  );
}
