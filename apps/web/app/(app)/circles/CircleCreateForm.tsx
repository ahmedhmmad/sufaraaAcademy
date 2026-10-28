'use client';

import { useRouter } from 'next/navigation';
import { useState, type FormEvent } from 'react';
import { btnGhost, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export interface ProgramOption {
  id: string;
  name: string;
  type: string;
  /** المراكز المسموح لها (تُستعمل لمشرف المركز؛ الإدارة العامة ترى كل البرامج) */
  allowedCenters: string[];
}

/**
 * فتح حلقة أو دورة في مركز: **من برنامج** في الكتالوج (الأصل)، أو حلقة جديدة بلا برنامج للإدارة العامة فقط.
 * مشرف المركز يرى البرامج المسموح بها لمركزه وحدها.
 */
export function CircleCreateForm({ centers, defaultCenterId, programs, isGlobal }: { centers: { id: string; name: string }[]; defaultCenterId?: string; programs: ProgramOption[]; isGlobal: boolean }) {
  const router = useRouter();
  const { busy, error, ready, run } = useAction();
  const [open, setOpen] = useState(false);
  const [center, setCenter] = useState(defaultCenterId ?? '');
  const [mode, setMode] = useState<'program' | 'free'>('program');
  const [programId, setProgramId] = useState('');
  const [name, setName] = useState('');

  const available = programs.filter((p) => !center || isGlobal || p.allowedCenters.includes(center));
  const program = available.find((p) => p.id === programId);

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const capacity = String(f.get('capacity') ?? '').trim();
    if (mode === 'program') {
      await run(() => rpc<{ id: string }>('create_circle_from_program', { p_center: center, p_program: programId, p_name: name, p_capacity: capacity ? Number(capacity) : null }), {
        refresh: false,
        onOk: (c) => router.push(`/circles/${c.id}`),
      });
      return;
    }
    await run(
      async () => {
        const created = await rpc<{ id: string }>('upsert_circle', {
          p_center: center,
          p_name: String(f.get('name')),
          p_type: String(f.get('type')),
          p_gender: String(f.get('gender')),
          p_level: String(f.get('level') ?? '') || null,
          p_capacity: capacity ? Number(capacity) : null,
        });
        if (!created.ok) return created;
        const dm = String(f.get('delivery_mode'));
        if (dm !== 'in_person' || String(f.get('location') ?? '').trim() || String(f.get('meeting_link') ?? '').trim()) {
          const d = await rpc('set_circle_details', { p_circle: created.data.id, p_delivery_mode: dm, p_location: String(f.get('location') ?? ''), p_meeting_link: String(f.get('meeting_link') ?? '') });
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
    <Card title="فتح حلقة أو دورة في مركز" className="w-full">
      <form method="post" onSubmit={onSubmit} className="grid gap-3 sm:grid-cols-2" noValidate>
        <Field label="المركز" htmlFor="ci-center">
          <select id="ci-center" required value={center} onChange={(e) => { setCenter(e.target.value); setProgramId(''); }} className={inputCls}>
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
        {isGlobal ? (
          <Field label="طريقة الإنشاء" htmlFor="ci-mode">
            <select id="ci-mode" value={mode} onChange={(e) => setMode(e.target.value as 'program' | 'free')} className={inputCls}>
              <option value="program">من برنامج في الكتالوج (موصى به)</option>
              <option value="free">حلقة جديدة بلا برنامج</option>
            </select>
          </Field>
        ) : null}

        {mode === 'program' ? (
          <>
            <Field label="البرنامج" htmlFor="ci-program" hint={isGlobal ? 'أنشئ برامج جديدة من صفحة «البرامج»' : 'البرامج التي سمحت الإدارة لمركزك بتنفيذها'}>
              <select
                id="ci-program"
                required
                value={programId}
                onChange={(e) => {
                  setProgramId(e.target.value);
                  const p = available.find((x) => x.id === e.target.value);
                  if (p && !name) setName(p.name);
                }}
                className={inputCls}
              >
                <option value="" disabled>
                  {available.length ? 'اختر برنامجاً' : center ? 'لا برامج مسموحة لهذا المركز' : 'اختر المركز أولاً'}
                </option>
                {(
                  [
                    ['حلقات التحفيظ', available.filter((p) => p.type === 'hifz')],
                    ['الدورات', available.filter((p) => p.type === 'course')],
                  ] as const
                ).map(([label, list]) =>
                  list.length ? (
                    <optgroup key={label} label={label}>
                      {list.map((p) => (
                        <option key={p.id} value={p.id}>
                          {p.name}
                        </option>
                      ))}
                    </optgroup>
                  ) : null,
                )}
              </select>
            </Field>
            <Field label="اسم الحلقة في المركز" htmlFor="ci-pname" hint="يُقترح اسم البرنامج؛ عدّله إن لزم (فريد داخل المركز)">
              <input id="ci-pname" value={name} onChange={(e) => setName(e.target.value)} maxLength={120} className={inputCls} />
            </Field>
            <Field label="السعة القصوى" htmlFor="ci-pcap" hint="اتركها فارغة لسعة البرنامج الافتراضية">
              <input id="ci-pcap" name="capacity" type="number" min={1} max={500} className={inputCls} />
            </Field>
            {program ? <p className="self-end text-sm text-ink-muted">النوع: {program.type === 'hifz' ? 'حلقة تحفيظ' : 'دورة'}. بقية الخصائص (المنهج والفئة وطريقة الانعقاد) تُؤخذ من البرنامج.</p> : null}
          </>
        ) : (
          <>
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
            <Field label="طريقة الانعقاد" htmlFor="ci-dm">
              <select id="ci-dm" name="delivery_mode" className={inputCls} defaultValue="in_person">
                <option value="in_person">وجاهي</option>
                <option value="online">أونلاين</option>
                <option value="hybrid">وجاهي وأونلاين</option>
              </select>
            </Field>
            <Field label="المكان" htmlFor="ci-loc">
              <input id="ci-loc" name="location" maxLength={300} className={inputCls} />
            </Field>
            <Field label="رابط اللقاء (للأونلاين)" htmlFor="ci-link">
              <input id="ci-link" name="meeting_link" maxLength={500} dir="ltr" className={inputCls} placeholder="https://" />
            </Field>
          </>
        )}
        <div className="flex flex-wrap items-center gap-2 sm:col-span-2">
          <button type="submit" className={btnPrimary} disabled={busy || !ready || !center || (mode === 'program' && !programId)}>
            {busy ? 'جارٍ الإنشاء…' : 'إنشاء'}
          </button>
          <button type="button" className={btnGhost} onClick={() => setOpen(false)}>
            إلغاء
          </button>
          {error ? <Notice kind="error">{error}</Notice> : null}
        </div>
      </form>
    </Card>
  );
}
