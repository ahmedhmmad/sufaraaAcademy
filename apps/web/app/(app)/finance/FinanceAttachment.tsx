'use client';

import { btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { useAction } from '@/lib/use-action';

export function FinanceAttachment({ endpoint, label, invoice = false }: { endpoint: string; label: string; invoice?: boolean }) {
  const action = useAction();
  return <form className="space-y-3" onSubmit={(event) => {
    event.preventDefault();
    const body = new FormData(event.currentTarget);
    const form = event.currentTarget;
    if (invoice) body.set('invoice', '1');
    void action.run(async () => {
      try {
        const response = await fetch(endpoint, { method: 'POST', body });
        const data = await response.json();
        if (response.ok) return { ok: true, data };
        return { ok: false, code: data.code, message: data.message_ar ?? data.message ?? 'تعذّر رفع المستند' };
      } catch {
        return { ok: false, code: 'upload', message: 'تعذّر الاتصال لرفع المستند' };
      }
    }, { success: 'أُرفق المستند', onOk: () => form.reset() });
  }}>
    <Field label={label} htmlFor={endpoint}>
      <input id={endpoint} name="file" type="file" accept="application/pdf,image/png,image/jpeg,image/webp" required className={inputCls} />
    </Field>
    <button className={btnPrimary} disabled={!action.ready || action.busy}>{invoice ? 'إرفاق الفاتورة وإتمام الطلبية' : 'إرفاق المستند'}</button>
    {action.error ? <Notice kind="error">{action.error}</Notice> : action.done ? <Notice kind="success">{action.done}</Notice> : null}
  </form>;
}
