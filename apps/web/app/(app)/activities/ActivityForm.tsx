'use client';

// نموذج الفعالية (D141): إعداد جديدة من صفحة الحلقة، أو تعديل مسودة أو مُعادة. الحفظ لا يرسلها للاعتماد.
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { ACTIVITY_KINDS, type Activity } from '@/lib/activities';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function ActivityForm({ circleId, activity, today, onDone }: { circleId: string; activity?: Activity; today: string; onDone?: () => void }) {
  const router = useRouter();
  const { busy, error, ready, run } = useAction();
  const [f, setF] = useState({
    kind: activity?.kind ?? 'honor',
    title: activity?.title ?? '',
    details: activity?.details ?? '',
    date: activity?.date ?? today,
    time_from: activity?.time_from?.slice(0, 5) ?? '',
    time_to: activity?.time_to?.slice(0, 5) ?? '',
    place: activity?.place ?? '',
    needs: activity?.needs ?? '',
  });
  const set = (k: keyof typeof f) => (e: { target: { value: string } }) => setF((x) => ({ ...x, [k]: e.target.value }));
  const id = activity?.id ?? 'new';

  return (
    <form
      className="space-y-4"
      onSubmit={(e) => {
        e.preventDefault();
        void run(
          () =>
            rpc<Activity>('save_activity', {
              p_id: activity?.id ?? null,
              p_circle: circleId,
              p_kind: f.kind,
              p_title: f.title,
              p_details: f.details,
              p_date: f.date,
              p_time_from: f.time_from || null,
              p_time_to: f.time_to || null,
              p_place: f.place,
              p_needs: f.needs,
              p_expected: activity?.version ?? null,
            }),
          {
            onOk: (a) => {
              onDone?.();
              if (!activity) router.push(`/activities/${a.id}`);
            },
          },
        );
      }}
    >
      <div className="grid gap-4 sm:grid-cols-2">
        <Field label="نوع الفعالية" htmlFor={`ak-${id}`}>
          <select id={`ak-${id}`} value={f.kind} onChange={set('kind')} className={inputCls}>
            {ACTIVITY_KINDS.map(([k, l]) => (
              <option key={k} value={k}>
                {l}
              </option>
            ))}
          </select>
        </Field>
        <Field label="العنوان" htmlFor={`at-${id}`}>
          <input id={`at-${id}`} required minLength={2} maxLength={120} value={f.title} onChange={set('title')} className={inputCls} placeholder="مثل: حفل تكريم حفّاظ الحلقة" />
        </Field>
        <Field label="التاريخ" htmlFor={`ad-${id}`}>
          <input id={`ad-${id}`} type="date" required min={today} value={f.date} onChange={set('date')} className={inputCls} />
        </Field>
        <div className="grid grid-cols-2 gap-3">
          <Field label="من الساعة" htmlFor={`af-${id}`}>
            <input id={`af-${id}`} type="time" value={f.time_from} onChange={set('time_from')} className={inputCls} />
          </Field>
          <Field label="إلى الساعة" htmlFor={`ae-${id}`}>
            <input id={`ae-${id}`} type="time" value={f.time_to} onChange={set('time_to')} className={inputCls} />
          </Field>
        </div>
        <Field label="المكان" htmlFor={`ap-${id}`}>
          <input id={`ap-${id}`} maxLength={120} value={f.place} onChange={set('place')} className={inputCls} />
        </Field>
        <Field label="الاحتياجات أو التكلفة (اختياري)" htmlFor={`an-${id}`} hint="نصاً، مثل الجوائز والضيافة؛ لا يُنشئ طلبية مالية">
          <input id={`an-${id}`} maxLength={500} value={f.needs} onChange={set('needs')} className={inputCls} />
        </Field>
      </div>
      <Field label="التفاصيل" htmlFor={`ax-${id}`}>
        <textarea id={`ax-${id}`} rows={3} maxLength={1000} value={f.details} onChange={set('details')} className={inputCls} />
      </Field>
      {error ? <Notice kind="error">{error}</Notice> : null}
      <button type="submit" disabled={busy || !ready} className={btnPrimary}>
        {activity ? 'حفظ التعديل' : 'حفظ المسودة'}
      </button>
    </form>
  );
}
