'use client';

// «اللقب» (spec/45، D127): يُطبع قبل الاسم في الرسميات فقط. يضبطه الموظف لنفسه، أو الإدارة من صفحة الموظف.
import { useState } from 'react';
import { btnPrimary, Notice, inputCls } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export const HONORIFICS = ['الشيخ', 'الشيخة', 'الأستاذ', 'الأستاذة', 'أ.', 'د.', 'م.', 'القارئ', 'القارئة', 'الحافظ', 'الحافظة'];

export { withHonorific } from '@/lib/honorific';
import { withHonorific } from '@/lib/honorific';

export function HonorificField({ userId, initial, name }: { userId: string; initial: string | null; name: string }) {
  const { busy, error, done, ready, run } = useAction();
  const preset = initial && HONORIFICS.includes(initial) ? initial : initial ? 'other' : '';
  const [choice, setChoice] = useState(preset);
  const [custom, setCustom] = useState(preset === 'other' ? (initial ?? '') : '');
  const value = choice === 'other' ? custom.trim() : choice;
  return (
    <div className="space-y-2">
      <div className="flex flex-wrap items-center gap-2">
        <select aria-label="اللقب" value={choice} onChange={(e) => setChoice(e.target.value)} className={`${inputCls} w-44`}>
          <option value="">بلا لقب</option>
          {HONORIFICS.map((h) => <option key={h} value={h}>{h}</option>)}
          <option value="other">لقب آخر…</option>
        </select>
        {choice === 'other' ? (
          <input aria-label="لقب آخر" value={custom} maxLength={30} onChange={(e) => setCustom(e.target.value)} placeholder="مثل: فضيلة الشيخ" className={`${inputCls} w-48`} />
        ) : null}
        <button type="button" className={btnPrimary} disabled={busy || !ready || (choice === 'other' && !custom.trim()) || value === (initial ?? '')}
          onClick={() => run(() => rpc('set_honorific', { p_user: userId, p_value: value || null }), { success: 'حُفظ اللقب' })}>
          حفظ
        </button>
      </div>
      <p className="text-sm text-ink-muted">يظهر في التوقيع هكذا: <b className="text-navy">{withHonorific(name, value || null)}</b></p>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}
