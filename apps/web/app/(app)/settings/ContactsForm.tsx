'use client';

import { useState } from 'react';
import { btnPrimary, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { CONTACT_FIELDS, type AcademyContacts, type ContactKey } from '@/lib/contacts';
import { useAction } from '@/lib/use-action';

/** وسائل اتصال الأكاديمية (D116): القيمة، وعلامة «في ذيل المطبوعات» لكل منها */
export function ContactsForm({ initial }: { initial: AcademyContacts }) {
  const { busy, error, ready, run } = useAction();
  const [fields, setFields] = useState<Partial<Record<ContactKey, string>>>(
    Object.fromEntries(CONTACT_FIELDS.map((f) => [f.key, initial.fields?.[f.key] ?? ''])) as Partial<Record<ContactKey, string>>,
  );
  const [show, setShow] = useState<Set<ContactKey>>(new Set(initial.show ?? []));
  return (
    <form
      className="space-y-3"
      onSubmit={async (e) => {
        e.preventDefault();
        await run(() => rpc('set_academy_contacts', { p_value: { fields, show: [...show] } }), { success: 'حُفظت وسائل الاتصال' });
      }}
    >
      <ul className="divide-y divide-line-soft">
        {CONTACT_FIELDS.map((f) => (
          <li key={f.key} className="grid items-center gap-2 py-2 sm:grid-cols-[7rem_1fr_auto]">
            <label htmlFor={`ct-${f.key}`} className="text-sm font-bold text-gold-700">{f.label}</label>
            <input
              id={`ct-${f.key}`}
              dir={f.ltr ? 'ltr' : 'rtl'}
              value={fields[f.key] ?? ''}
              maxLength={200}
              onChange={(e) => setFields((v) => ({ ...v, [f.key]: e.target.value }))}
              className={`${inputCls} h-10`}
            />
            <label className="flex items-center gap-1.5 text-xs font-bold text-primary-container">
              <input
                type="checkbox"
                checked={show.has(f.key)}
                onChange={(e) =>
                  setShow((s) => {
                    const n = new Set(s);
                    if (e.target.checked) n.add(f.key);
                    else n.delete(f.key);
                    return n;
                  })
                }
              />
              في ذيل المطبوعات
            </label>
          </li>
        ))}
      </ul>
      <p className="text-xs text-ink-muted">ما عليه علامة يظهر أسفل ورق الأكاديمية في كل تقرير PDF (التقارير الشهرية والكشوف والطلبيات والإيصالات والمالية). الجوال بصيغة 00 الدولية.</p>
      <button type="submit" className={btnPrimary} disabled={busy || !ready}>{busy ? '…' : 'حفظ'}</button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </form>
  );
}
