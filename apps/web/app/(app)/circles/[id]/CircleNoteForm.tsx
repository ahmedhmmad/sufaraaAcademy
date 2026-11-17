'use client';

import { useState } from 'react';
import { btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** الملاحظة الداخلية للدورة (D114): تميّز المجموعات بالموعد أو غيره، تظهر بجانب الاسم في الشاشات ولا تُطبع */
export function CircleNoteForm({ circleId, note, subCode }: { circleId: string; note: string | null; subCode: string | null }) {
  const { busy, error, ready, run } = useAction();
  const [value, setValue] = useState(note ?? '');
  return (
    <div className="space-y-2">
      <Field label={`ملاحظة داخلية بجانب الاسم (لا تُطبع)${subCode ? ` — الكود الفرعي ${subCode}` : ''}`} htmlFor="cn-note" hint="مثل: السبت والاثنين والأربعاء 4–6، أو السابع أ">
        <input id="cn-note" value={value} maxLength={60} onChange={(e) => setValue(e.target.value)} className={inputCls} />
      </Field>
      <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => run(() => rpc('set_circle_note', { p_circle: circleId, p_note: value }), { success: 'حُفظت الملاحظة' })}>
        {busy ? '…' : 'حفظ الملاحظة'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
