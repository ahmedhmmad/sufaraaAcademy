'use client';

// أوزان معيار «الأكثر اجتهاداً» (D104): تضعها الإدارة، والمجموع = مجموع (القيمة × الوزن) لكل بند.
import type { FormEvent } from 'react';
import { btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

const WEIGHT_LABELS: Record<string, string> = {
  new_pages: 'كل صفحة حفظ جديد',
  review_pages: 'كل صفحة مراجعة',
  reading_pages: 'كل صفحة قراءة عربية',
  tathbeet_pages: 'كل صفحة تثبيت',
  attendance_days: 'كل يوم حضور',
  work_days: 'كل يوم له تسميع',
};

export function WeightsForm({ weights }: { weights: Record<string, number> }) {
  const { busy, error, done, ready, run } = useAction();
  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const out: Record<string, number> = {};
    for (const k of Object.keys(WEIGHT_LABELS)) out[k] = Number(String(f.get(k) ?? '0').replace(',', '.')) || 0;
    await run(() => rpc('set_ranking_weights', { p_weights: out }), { success: 'حُفظت الأوزان' });
  }
  return (
    <form method="post" onSubmit={onSubmit} className="space-y-3">
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
        {Object.entries(WEIGHT_LABELS).map(([k, label]) => (
          <Field key={k} label={label} htmlFor={`w-${k}`}>
            <input id={`w-${k}`} name={k} defaultValue={String(weights[k] ?? 0)} inputMode="decimal" dir="ltr" className={inputCls} />
          </Field>
        ))}
      </div>
      <button type="submit" className={btnPrimary} disabled={busy || !ready}>{busy ? 'جارٍ الحفظ…' : 'حفظ الأوزان'}</button>
      {done ? <Notice kind="success">{done}</Notice> : null}
      {error ? <Notice kind="error">{error}</Notice> : null}
    </form>
  );
}
