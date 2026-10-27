'use client';

import type { FormEvent } from 'react';
import { btnDanger, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function MfaPolicyForm({ enforced }: { enforced: boolean }) {
  const { busy, error, done, ready, run } = useAction();

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget;
    const reason = String(new FormData(form).get('reason') ?? '');
    await run(() => rpc('set_mfa_enforcement', { p_enabled: !enforced, p_reason: reason }), {
      success: enforced ? 'عُطِّلت المصادقة الثنائية' : 'فُعِّلت المصادقة الثنائية',
      onOk: () => form.reset(),
    });
  }

  return (
    <form onSubmit={onSubmit} className="space-y-3">
      <Field label={enforced ? 'سبب التعطيل' : 'سبب التفعيل'} htmlFor="reason" hint="5 أحرف على الأقل، ويُحفظ في السجل">
        <input id="reason" name="reason" required minLength={5} className={inputCls} />
      </Field>
      <button type="submit" className={enforced ? btnDanger : btnPrimary} disabled={busy || !ready}>
        {busy ? 'جارٍ الحفظ…' : enforced ? 'تعطيل المصادقة الثنائية' : 'تفعيل المصادقة الثنائية'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
      {done ? <Notice kind="success">{done}</Notice> : null}
    </form>
  );
}
