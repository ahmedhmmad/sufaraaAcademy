'use client';

import { useState, type FormEvent } from 'react';
import { btnGhost, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { COUNTRIES } from '@/lib/countries';
import { useAction } from '@/lib/use-action';

export function CenterCreateForm() {
  const { busy, error, done, ready, run } = useAction();
  const [open, setOpen] = useState(false);
  const [country, setCountry] = useState(COUNTRIES[0]!);
  const [currency, setCurrency] = useState(COUNTRIES[0]!.currency);
  const [timezone, setTimezone] = useState(COUNTRIES[0]!.timezone);

  function pickCountry(code: string) {
    const c = COUNTRIES.find((x) => x.code === code) ?? COUNTRIES[0]!;
    setCountry(c);
    setCurrency(c.currency);
    setTimezone(c.timezone);
  }

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget;
    const f = new FormData(form);
    await run(
      () =>
        rpc('upsert_center', {
          p_name: String(f.get('name')),
          p_code: String(f.get('code')),
          p_country: country.code,
          p_currency: currency,
          p_timezone: timezone,
          p_address: String(f.get('address') ?? '') || null,
          p_phone: String(f.get('phone') ?? '') || null,
        }),
      { success: 'أُضيف المركز', onOk: () => form.reset() },
    );
  }

  if (!open) {
    return (
      <button type="button" className={btnPrimary} onClick={() => setOpen(true)}>
        إضافة مركز
      </button>
    );
  }

  return (
    <Card title="مركز جديد" className="w-full">
      <form method="post" onSubmit={onSubmit} className="grid gap-3 sm:grid-cols-2" noValidate>
        <Field label="اسم المركز" htmlFor="c-name">
          <input id="c-name" name="name" required minLength={2} maxLength={120} className={inputCls} />
        </Field>
        <Field label="رمز المركز" htmlFor="c-code" hint="حروف لاتينية كبيرة وأرقام، 2 إلى 16 (مثل CAIRO1)">
          <input id="c-code" name="code" required dir="ltr" pattern="[A-Za-z0-9_-]{2,16}" className={`${inputCls} text-left uppercase`} />
        </Field>
        <Field label="البلد" htmlFor="c-country" hint="تحدد عملة المركز ومنطقته الزمنية (يمكن تعديلهما)">
          <select id="c-country" className={inputCls} value={country.code} onChange={(e) => pickCountry(e.target.value)}>
            {COUNTRIES.map((c) => (
              <option key={c.code} value={c.code}>
                {c.name}
              </option>
            ))}
          </select>
        </Field>
        <Field label="العملة" htmlFor="c-currency">
          <input id="c-currency" dir="ltr" maxLength={3} value={currency} onChange={(e) => setCurrency(e.target.value.toUpperCase())} className={`${inputCls} text-left`} />
        </Field>
        <Field label="المنطقة الزمنية" htmlFor="c-tz">
          <input id="c-tz" dir="ltr" value={timezone} onChange={(e) => setTimezone(e.target.value)} className={`${inputCls} text-left`} />
        </Field>
        <Field label="الهاتف" htmlFor="c-phone">
          <input id="c-phone" name="phone" dir="ltr" maxLength={30} className={`${inputCls} text-left`} />
        </Field>
        <div className="sm:col-span-2">
          <Field label="العنوان" htmlFor="c-address">
            <input id="c-address" name="address" maxLength={200} className={inputCls} />
          </Field>
        </div>
        <div className="flex flex-wrap items-center gap-2 sm:col-span-2">
          <button type="submit" className={btnPrimary} disabled={busy || !ready}>
            {busy ? 'جارٍ الحفظ…' : 'حفظ المركز'}
          </button>
          <button type="button" className={btnGhost} onClick={() => setOpen(false)}>
            إغلاق
          </button>
          {error ? <Notice kind="error">{error}</Notice> : null}
          {done ? <Notice kind="success">{done}</Notice> : null}
        </div>
      </form>
    </Card>
  );
}
