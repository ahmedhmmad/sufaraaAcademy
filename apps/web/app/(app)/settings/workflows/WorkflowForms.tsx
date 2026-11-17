'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** صلاحيات الاعتماد المتاحة لخطوات الطلبيات */
const APPROVERS: { code: string; label: string }[] = [
  { code: 'requests.approve:center', label: 'مشرف المركز' },
  { code: 'requests.approve:secretary', label: 'السكرتير' },
  { code: 'requests.approve:general', label: 'المشرف العام' },
  { code: 'requests.approve:admin', label: 'المدير' },
  // D110-ب: رئيس قسم التحفيظ أو مدير الدورات بحسب «قسم» الطلبية (طلبية بلا قسم: تُتخطى إلى التصعيد)
  { code: 'requests.approve:department', label: 'رئيس القسم (بحسب قسم الطلبية)' },
];

interface Step {
  name: string;
  approver_permissions: string[];
  scope: 'entity_center' | 'academy';
  can_edit: boolean;
  allow_same_actor_as_previous: boolean;
  skip_if_requester_eligible?: boolean;
}
export interface Definition {
  id: string;
  name: string;
  priority: number;
  active: boolean;
  conditions: { min_amount?: number; max_amount?: number };
  steps: Step[] | null;
}

const NEW_STEP: Step = { name: '', approver_permissions: [], scope: 'academy', can_edit: false, allow_same_actor_as_previous: false, skip_if_requester_eligible: false };

export function WorkflowEditor({ initial }: { initial?: Definition }) {
  const router = useRouter();
  const { busy, error, ready, run } = useAction();
  const [steps, setSteps] = useState<Step[]>(initial?.steps?.length ? initial.steps : [{ ...NEW_STEP }]);
  const set = (i: number, patch: Partial<Step>) => setSteps((s) => s.map((x, k) => (k === i ? { ...x, ...patch } : x)));

  return (
    <form
      className="space-y-4"
      onSubmit={async (e) => {
        e.preventDefault();
        const f = new FormData(e.currentTarget);
        const num = (k: string) => (String(f.get(k) ?? '').trim() === '' ? undefined : Number(f.get(k)));
        const conditions = Object.fromEntries(Object.entries({ min_amount: num('min'), max_amount: num('max') }).filter(([, v]) => v !== undefined));
        await run(
          () =>
            rpc('save_workflow_definition', {
              p_id: initial?.id ?? null,
              p_entity_type: 'request',
              p_name: String(f.get('name')),
              p_conditions: conditions,
              p_priority: Number(f.get('priority') || 0),
              p_active: f.get('active') === 'on',
              p_steps: steps,
            }),
          { success: 'حُفظ المسار', onOk: () => router.refresh() },
        );
      }}
    >
      <div className="grid gap-3 sm:grid-cols-4">
        <Field label="اسم المسار" htmlFor={`wf-name-${initial?.id ?? 'new'}`}>
          <input id={`wf-name-${initial?.id ?? 'new'}`} name="name" required minLength={2} maxLength={200} defaultValue={initial?.name ?? ''} className={inputCls} />
        </Field>
        <Field label="الأولوية" htmlFor={`wf-pr-${initial?.id ?? 'new'}`} hint="الأعلى يُختار أولاً">
          <input id={`wf-pr-${initial?.id ?? 'new'}`} name="priority" type="number" defaultValue={initial?.priority ?? 10} className={inputCls} />
        </Field>
        <Field label="من مبلغ" htmlFor={`wf-min-${initial?.id ?? 'new'}`} hint="اتركه فارغاً لكل المبالغ">
          <input id={`wf-min-${initial?.id ?? 'new'}`} name="min" inputMode="decimal" dir="ltr" defaultValue={initial?.conditions?.min_amount ?? ''} className={inputCls} />
        </Field>
        <Field label="إلى مبلغ" htmlFor={`wf-max-${initial?.id ?? 'new'}`}>
          <input id={`wf-max-${initial?.id ?? 'new'}`} name="max" inputMode="decimal" dir="ltr" defaultValue={initial?.conditions?.max_amount ?? ''} className={inputCls} />
        </Field>
      </div>
      <label className="flex items-center gap-2 text-sm font-bold">
        <input type="checkbox" name="active" defaultChecked={initial?.active ?? true} /> المسار نشط
      </label>

      <ol className="space-y-2">
        {steps.map((s, i) => (
          <li key={i} className="space-y-2 rounded-xl border border-line bg-navy-50/40 p-3">
            <div className="flex flex-wrap items-center gap-2">
              <b className="text-navy">الخطوة {i + 1}</b>
              <input value={s.name} onChange={(e) => set(i, { name: e.target.value })} required minLength={2} maxLength={120} placeholder="اسم الخطوة" aria-label={`اسم الخطوة ${i + 1}`} className={`${inputCls} max-w-xs`} />
              <select value={s.scope} onChange={(e) => set(i, { scope: e.target.value as Step['scope'] })} aria-label={`نطاق الخطوة ${i + 1}`} className={`${inputCls} max-w-xs`}>
                <option value="entity_center">في مركز الطلبية</option>
                <option value="academy">على مستوى الأكاديمية</option>
              </select>
              <button type="button" className={btnGhost} disabled={steps.length === 1} onClick={() => setSteps((x) => x.filter((_, k) => k !== i))}>
                حذف الخطوة
              </button>
            </div>
            <div className="flex flex-wrap gap-x-4 gap-y-1 text-sm">
              <span className="text-gold-700">يعتمدها:</span>
              {APPROVERS.map((a) => (
                <label key={a.code} className="flex items-center gap-1">
                  <input
                    type="checkbox"
                    checked={s.approver_permissions.includes(a.code)}
                    onChange={(e) => set(i, { approver_permissions: e.target.checked ? [...s.approver_permissions, a.code] : s.approver_permissions.filter((x) => x !== a.code) })}
                  />
                  {a.label}
                </label>
              ))}
            </div>
            <div className="flex flex-wrap gap-x-4 gap-y-1 text-sm">
              <label className="flex items-center gap-1">
                <input type="checkbox" checked={s.can_edit} onChange={(e) => set(i, { can_edit: e.target.checked })} /> تعدّل الكميات والأسعار المعتمدة
              </label>
              <label className="flex items-center gap-1">
                <input type="checkbox" checked={s.allow_same_actor_as_previous} onChange={(e) => set(i, { allow_same_actor_as_previous: e.target.checked })} /> يجوز أن يعتمدها من اعتمد خطوة سابقة (D27)
              </label>
              <label className="flex items-center gap-1">
                <input type="checkbox" checked={!!s.skip_if_requester_eligible} onChange={(e) => set(i, { skip_if_requester_eligible: e.target.checked })} /> تُتخطى إن كان صاحب الطلب ممن يعتمدها (مثل طلبية المشرف نفسه)
              </label>
            </div>
          </li>
        ))}
      </ol>
      <div className="flex flex-wrap items-center gap-2">
        <button type="button" className={btnGhost} disabled={steps.length >= 10} onClick={() => setSteps((x) => [...x, { ...NEW_STEP }])}>
          إضافة خطوة
        </button>
        <button type="submit" className={btnPrimary} disabled={busy || !ready || steps.some((s) => !s.approver_permissions.length)}>
          {busy ? 'جارٍ الحفظ…' : 'حفظ المسار'}
        </button>
        {steps.some((s) => !s.approver_permissions.length) ? <span className="text-xs text-ink-muted">اختر من يعتمد كل خطوة</span> : null}
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </form>
  );
}

export function RequestTypesEditor({ types }: { types: { id: string; name: string; has_financial_value: boolean; active: boolean }[] }) {
  const router = useRouter();
  const { busy, error, ready, run } = useAction();
  const save = (p: { id: string | null; name: string; fin: boolean; active: boolean }) =>
    run(() => rpc('save_request_type', { p_id: p.id, p_name: p.name, p_has_financial_value: p.fin, p_active: p.active }), { onOk: () => router.refresh() });

  return (
    <div className="space-y-3">
      <ul className="divide-y divide-line rounded-xl border border-line text-sm">
        {types.map((t) => (
          <li key={t.id} className="flex flex-wrap items-center justify-between gap-2 px-3 py-2">
            <span className={t.active ? 'font-bold text-navy' : 'text-ink-muted line-through'}>
              {t.name} <span className="text-xs font-normal text-ink-muted">{t.has_financial_value ? '(بقيمة مالية)' : '(بلا قيمة مالية)'}</span>
            </span>
            <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => void save({ id: t.id, name: t.name, fin: t.has_financial_value, active: !t.active })}>
              {t.active ? 'إيقاف' : 'تفعيل'}
            </button>
          </li>
        ))}
      </ul>
      <form
        className="flex flex-wrap items-end gap-2"
        onSubmit={async (e) => {
          e.preventDefault();
          const f = new FormData(e.currentTarget);
          await save({ id: null, name: String(f.get('name')), fin: f.get('fin') === 'on', active: true });
          e.currentTarget?.reset();
        }}
      >
        <Field label="نوع جديد" htmlFor="rt-name">
          <input id="rt-name" name="name" required minLength={2} maxLength={100} className={inputCls} />
        </Field>
        <label className="flex h-10 items-center gap-1 text-sm">
          <input type="checkbox" name="fin" defaultChecked /> له قيمة مالية
        </label>
        <button type="submit" className={btnPrimary} disabled={busy || !ready}>
          إضافة
        </button>
      </form>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
