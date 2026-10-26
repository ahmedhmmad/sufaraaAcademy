'use client';

import type { FormEvent } from 'react';
import { btnPrimary, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { WEEKDAYS_ORDERED } from '@/lib/labels';
import { useAction } from '@/lib/use-action';

export function ScheduleForm({ circleId, weekdays }: { circleId: string; weekdays: number[] }) {
  const { busy, error, done, ready, run } = useAction();
  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const days = new FormData(e.currentTarget).getAll('day').map(Number);
    await run(() => rpc('set_circle_schedule', { p_circle: circleId, p_weekdays: days }), { success: 'حُفظ الجدول' });
  }
  return (
    <form method="post" onSubmit={onSubmit} className="space-y-3">
      <fieldset className="flex flex-wrap gap-2">
        <legend className="mb-2 text-sm text-slate-600">أيام انعقاد الحلقة (منها تُحدَّد أيام استحقاق المعلم، ولا يُستنتج غياب من يوم غير مجدول)</legend>
        {WEEKDAYS_ORDERED.map(([iso, label]) => (
          <label key={iso} className="inline-flex cursor-pointer items-center gap-1.5 rounded-lg border border-slate-300 bg-white px-3 py-1.5 text-sm has-[:checked]:border-navy has-[:checked]:bg-navy has-[:checked]:text-white">
            <input type="checkbox" name="day" value={iso} defaultChecked={weekdays.includes(iso)} className="sr-only" />
            {label}
          </label>
        ))}
      </fieldset>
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
