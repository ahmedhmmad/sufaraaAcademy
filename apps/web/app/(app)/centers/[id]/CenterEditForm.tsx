'use client';

import type { FormEvent } from 'react';
import { btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

interface CenterRow {
  id: string;
  name: string;
  code: string;
  address: string | null;
  phone: string | null;
  timezone: string;
  active: boolean;
  version: number;
  settings: Record<string, unknown>;
}

export function CenterEditForm({ center, canManage, canSettings }: { center: CenterRow; canManage: boolean; canSettings: boolean }) {
  const { busy, error, done, ready, run } = useAction();

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    await run(
      () =>
        rpc('upsert_center', {
          p_id: center.id,
          p_name: String(f.get('name')),
          p_code: String(f.get('code')),
          p_timezone: String(f.get('timezone')),
          p_address: String(f.get('address') ?? ''),
          p_phone: String(f.get('phone') ?? ''),
          p_active: f.get('active') === 'on',
          ...(canSettings ? { p_settings: { allow_supervisor_manage: f.get('allow_supervisor_manage') === 'on' } } : {}),
          p_expected_version: center.version,
        }),
      { success: 'حُفظت التعديلات' },
    );
  }

  return (
    <Card title="بيانات المركز">
      <form method="post" onSubmit={onSubmit} className="grid gap-3 sm:grid-cols-2" noValidate>
        <Field label="الاسم" htmlFor="e-name">
          <input id="e-name" name="name" defaultValue={center.name} disabled={!canManage} required className={inputCls} />
        </Field>
        <Field label="الرمز" htmlFor="e-code">
          <input id="e-code" name="code" defaultValue={center.code} disabled={!canManage} dir="ltr" required className={`${inputCls} text-left`} />
        </Field>
        <Field label="المنطقة الزمنية" htmlFor="e-tz">
          <input id="e-tz" name="timezone" defaultValue={center.timezone} disabled={!canManage} dir="ltr" className={`${inputCls} text-left`} />
        </Field>
        <Field label="الهاتف" htmlFor="e-phone">
          <input id="e-phone" name="phone" defaultValue={center.phone ?? ''} disabled={!canManage} dir="ltr" className={`${inputCls} text-left`} />
        </Field>
        <div className="sm:col-span-2">
          <Field label="العنوان" htmlFor="e-address">
            <input id="e-address" name="address" defaultValue={center.address ?? ''} disabled={!canManage} className={inputCls} />
          </Field>
        </div>
        <label className="flex items-center gap-2 text-sm">
          <input type="checkbox" name="active" defaultChecked={center.active} disabled={!canManage} /> المركز نشط
        </label>
        {canSettings ? (
          <label className="flex items-start gap-2 text-sm">
            <input type="checkbox" name="allow_supervisor_manage" defaultChecked={center.settings.allow_supervisor_manage === true} className="mt-1" />
            <span>
              السماح لمشرف المركز بإضافة المعلمين والطلاب والحلقات داخل مركزه
              <span className="block text-xs text-slate-500">مغلق افتراضياً؛ القرار D4</span>
            </span>
          </label>
        ) : null}
        {canManage || canSettings ? (
          <div className="flex flex-wrap items-center gap-2 sm:col-span-2">
            <button type="submit" className={btnPrimary} disabled={busy || !ready}>
              {busy ? 'جارٍ الحفظ…' : 'حفظ'}
            </button>
            {error ? <Notice kind="error">{error}</Notice> : null}
            {done ? <Notice kind="success">{done}</Notice> : null}
          </div>
        ) : null}
      </form>
    </Card>
  );
}
