'use client';

import { useRouter } from 'next/navigation';
import { useState, type FormEvent } from 'react';
import { btnGhost, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function CircleCreateForm({ centers, defaultCenterId }: { centers: { id: string; name: string }[]; defaultCenterId?: string }) {
  const router = useRouter();
  const { busy, error, ready, run } = useAction();
  const [open, setOpen] = useState(false);

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const capacity = String(f.get('capacity') ?? '').trim();
    await run(
      async () => {
        const created = await rpc<{ id: string }>('upsert_circle', {
          p_center: String(f.get('center_id')),
          p_name: String(f.get('name')),
          p_type: String(f.get('type')),
          p_gender: String(f.get('gender')),
          p_level: String(f.get('level') ?? '') || null,
          p_capacity: capacity ? Number(capacity) : null,
        });
        if (!created.ok) return created;
        const mode = String(f.get('delivery_mode'));
        if (mode !== 'in_person' || String(f.get('location') ?? '').trim() || String(f.get('meeting_link') ?? '').trim()) {
          const d = await rpc('set_circle_details', {
            p_circle: created.data.id,
            p_delivery_mode: mode,
            p_location: String(f.get('location') ?? ''),
            p_meeting_link: String(f.get('meeting_link') ?? ''),
          });
          if (!d.ok) return d as never;
        }
        return created;
      },
      { refresh: false, onOk: (c) => router.push(`/circles/${c.id}`) },
    );
  }

  if (!open) {
    return (
      <button type="button" className={btnPrimary} onClick={() => setOpen(true)}>
        إضافة حلقة أو دورة
      </button>
    );
  }
  return (
    <Card title="حلقة جديدة" className="w-full">
      <form method="post" onSubmit={onSubmit} className="grid gap-3 sm:grid-cols-2" noValidate>
        <Field label="المركز" htmlFor="ci-center">
          <select id="ci-center" name="center_id" required defaultValue={defaultCenterId ?? ''} className={inputCls}>
            <option value="" disabled>
              اختر المركز
            </option>
            {centers.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </select>
        </Field>
        <Field label="الاسم" htmlFor="ci-name">
          <input id="ci-name" name="name" required minLength={2} maxLength={120} className={inputCls} />
        </Field>
        <Field label="النوع" htmlFor="ci-type" hint="يمكن تغييره لاحقاً من صفحة الحلقة">
          <select id="ci-type" name="type" className={inputCls} defaultValue="hifz">
            <option value="hifz">حلقة تحفيظ</option>
            <option value="course">دورة</option>
          </select>
        </Field>
        <Field label="الجنس" htmlFor="ci-gender">
          <select id="ci-gender" name="gender" className={inputCls} defaultValue="mixed">
            <option value="mixed">مختلطة</option>
            <option value="m">ذكور</option>
            <option value="f">إناث</option>
          </select>
        </Field>
        <Field label="المستوى" htmlFor="ci-level">
          <input id="ci-level" name="level" maxLength={60} className={inputCls} />
        </Field>
        <Field label="السعة القصوى" htmlFor="ci-cap" hint="اتركها فارغة لسعة مفتوحة">
          <input id="ci-cap" name="capacity" type="number" min={1} max={500} className={inputCls} />
        </Field>
        <Field label="طريقة الانعقاد" htmlFor="ci-mode">
          <select id="ci-mode" name="delivery_mode" className={inputCls} defaultValue="in_person">
            <option value="in_person">وجاهي</option>
            <option value="online">أونلاين</option>
            <option value="hybrid">وجاهي وأونلاين</option>
          </select>
        </Field>
        <Field label="المكان" htmlFor="ci-loc" hint="مثل: داخل المركز، أو مدرسة">
          <input id="ci-loc" name="location" maxLength={300} className={inputCls} />
        </Field>
        <Field label="رابط اللقاء (للأونلاين)" htmlFor="ci-link">
          <input id="ci-link" name="meeting_link" maxLength={500} dir="ltr" className={inputCls} placeholder="https://" />
        </Field>
        <div className="flex flex-wrap items-center gap-2 sm:col-span-2">
          <button type="submit" className={btnPrimary} disabled={busy || !ready}>
            {busy ? 'جارٍ الإنشاء…' : 'إنشاء'}
          </button>
          <button type="button" className={btnGhost} onClick={() => setOpen(false)}>
            إغلاق
          </button>
          {error ? <Notice kind="error">{error}</Notice> : null}
        </div>
      </form>
    </Card>
  );
}
