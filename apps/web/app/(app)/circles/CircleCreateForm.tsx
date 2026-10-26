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
      () =>
        rpc<{ id: string }>('upsert_circle', {
          p_center: String(f.get('center_id')),
          p_name: String(f.get('name')),
          p_type: String(f.get('type')),
          p_gender: String(f.get('gender')),
          p_level: String(f.get('level') ?? '') || null,
          p_capacity: capacity ? Number(capacity) : null,
        }),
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
        <Field label="النوع" htmlFor="ci-type" hint="لا يتغير بعد الإنشاء">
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
