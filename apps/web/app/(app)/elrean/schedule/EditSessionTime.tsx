'use client';

import { useActionState } from 'react';
import { btnGhost, inputCls } from '@/components/ui';
import { scheduleAction } from './actions';

export type EditableTime = { id: string; start: string; end: string };

function localValue(start: string, timezone: string) {
  const fields = Object.fromEntries(new Intl.DateTimeFormat('en-CA', {
    timeZone: timezone, year: 'numeric', month: '2-digit', day: '2-digit',
    hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
  }).formatToParts(new Date(start)).map(({ type, value }) => [type, value]));
  return `${fields.year}-${fields.month}-${fields.day}T${fields.hour}:${fields.minute}`;
}

export function EditSessionTime({ slot, timezone }: { slot: EditableTime; timezone: string }) {
  const [state, submit, pending] = useActionState(scheduleAction, { ok: false, text: '' });
  return (
    <details className="rounded-lg border border-line p-3">
      <summary className="cursor-pointer text-sm font-bold text-navy">تعديل الموعد</summary>
      <form action={submit} className="mt-3 space-y-3">
        <input type="hidden" name="operation" value="reschedule" />
        <input type="hidden" name="slot" value={slot.id} />
        <input type="hidden" name="timezone" value={timezone} />
        <input type="hidden" name="expected" value={slot.start} />
        <input type="hidden" name="expected_end" value={slot.end} />
        <div className="grid gap-3 sm:grid-cols-2">
          <label className="text-sm font-bold">بداية الحصة · <bdi>{timezone}</bdi>
            <input key={timezone} type="datetime-local" name="local" className={inputCls} defaultValue={localValue(slot.start, timezone)} required />
          </label>
          <label className="text-sm font-bold">المدة بالدقائق
            <input type="number" name="minutes" min={15} max={240} className={inputCls}
              defaultValue={Math.round((Date.parse(slot.end)-Date.parse(slot.start))/60_000)} required />
          </label>
        </div>
        <button type="submit" className={btnGhost} disabled={pending}>{pending ? 'جارٍ الحفظ…' : 'حفظ الموعد الجديد'}</button>
        {state.text && <p role="status" className={state.ok ? 'text-sm text-ok-fg' : 'text-sm text-bad-fg'}>{state.text}</p>}
      </form>
    </details>
  );
}
