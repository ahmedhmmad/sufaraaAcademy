'use client';

import { useState } from 'react';
import { btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** الاسم الفرعي للدورة (D114، كان «الملاحظة الداخلية»): يميّز المجموعات بالصف أو الموعد، ويظهر في الشاشات «الاسم - الفرعي» ولا يُطبع */
export function CircleNoteForm({ circleId, note, subCode }: { circleId: string; note: string | null; subCode: string | null }) {
  const { busy, error, ready, run } = useAction();
  const [value, setValue] = useState(note ?? '');
  return (
    <div className="space-y-2">
      <Field label={`الاسم الفرعي، يظهر بعد اسم الدورة (لا يُطبع)${subCode ? ` — الكود الفرعي ${subCode}` : ''}`} htmlFor="cn-note" hint="مثل: الثامن أ، أو السبت والاثنين والأربعاء">
        <input id="cn-note" value={value} maxLength={60} onChange={(e) => setValue(e.target.value)} className={inputCls} />
      </Field>
      <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => run(() => rpc('set_circle_note', { p_circle: circleId, p_note: value }), { success: 'حُفظ الاسم الفرعي' })}>
        {busy ? '…' : 'حفظ الاسم الفرعي'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
