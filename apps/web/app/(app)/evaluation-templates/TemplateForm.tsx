'use client';

import { useRouter } from 'next/navigation';
import { useState, type FormEvent } from 'react';
import { btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

interface Item {
  key: string;
  label: string;
  weight: number;
  max: number;
}
interface Band {
  min: number;
  label: string;
}
export interface TemplateDraft {
  name: string;
  kind: string;
  items: Item[];
  mistake: number;
  hesitation: number;
  passMark: number;
  bands: Band[];
  lockName?: boolean;
}

const KINDS: [string, string][] = [
  ['juz_test', 'اختبار جزء'],
  ['monthly', 'اختبار شهري'],
  ['recital', 'تسميع'],
  ['khatm', 'ختمة'],
  ['course_final', 'نهائي دورة'],
  ['course_test', 'اختبار دورة'],
];

const DEFAULT: TemplateDraft = {
  name: '',
  kind: 'juz_test',
  items: [
    { key: 'hifz', label: 'الحفظ', weight: 60, max: 60 },
    { key: 'tajweed', label: 'التجويد', weight: 20, max: 20 },
    { key: 'performance', label: 'الأداء', weight: 20, max: 20 },
  ],
  mistake: 2,
  hesitation: 0.5,
  passMark: 60,
  bands: [
    { min: 90, label: 'ممتاز' },
    { min: 80, label: 'جيد جداً' },
    { min: 70, label: 'جيد' },
    { min: 60, label: 'مقبول' },
    { min: 0, label: 'راسب' },
  ],
};

export function TemplateForm({ initial }: { initial?: TemplateDraft }) {
  const router = useRouter();
  const { busy, error, done, ready, run } = useAction();
  const [d, setD] = useState<TemplateDraft>(initial ?? DEFAULT);
  const sum = d.items.reduce((s, i) => s + (Number(i.weight) || 0), 0);

  const setItem = (idx: number, patch: Partial<Item>) => setD({ ...d, items: d.items.map((it, i) => (i === idx ? { ...it, ...patch } : it)) });
  const setBand = (idx: number, patch: Partial<Band>) => setD({ ...d, bands: d.bands.map((b, i) => (i === idx ? { ...b, ...patch } : b)) });

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const ok = await run(
      () =>
        rpc('upsert_evaluation_template', {
          p_name: d.name,
          p_kind: d.kind,
          p_criteria: {
            items: d.items.map((i) => ({ key: i.key.trim(), label: i.label.trim(), weight: Number(i.weight), max: Number(i.max) })),
            penalties: { mistake: Number(d.mistake) || 0, hesitation: Number(d.hesitation) || 0 },
            pass_mark: Number(d.passMark),
          },
          p_grade_bands: d.bands.map((b) => ({ min: Number(b.min), label: b.label.trim() })),
          p_client_op_id: crypto.randomUUID(),
        }),
      { success: 'حُفظ القالب', refresh: false },
    );
    if (ok !== null) router.replace('/evaluation-templates');
    router.refresh();
  }

  return (
    <form method="post" onSubmit={onSubmit} className="space-y-5" noValidate>
      <div className="grid gap-3 sm:grid-cols-2">
        <Field label="اسم القالب" htmlFor="t-name" hint={d.lockName ? 'الاسم ثابت: الحفظ ينشئ إصداراً جديداً بالاسم نفسه' : undefined}>
          <input id="t-name" value={d.name} onChange={(e) => setD({ ...d, name: e.target.value })} disabled={d.lockName} maxLength={120} required className={inputCls} />
        </Field>
        <Field label="النوع" htmlFor="t-kind">
          <select id="t-kind" value={d.kind} onChange={(e) => setD({ ...d, kind: e.target.value })} disabled={d.lockName} className={inputCls}>
            {KINDS.map(([k, l]) => (
              <option key={k} value={k}>
                {l}
              </option>
            ))}
          </select>
        </Field>
      </div>

      <fieldset className="space-y-2">
        <legend className="mb-1 text-sm font-medium text-slate-700">
          بنود التقييم <span className={sum === 100 ? 'text-emerald-700' : 'text-red-700'}>(مجموع الأوزان: {sum} من 100)</span>
        </legend>
        {d.items.map((it, i) => (
          <div key={i} className="grid grid-cols-2 gap-2 sm:grid-cols-[1fr_9rem_6rem_6rem_auto]">
            <input aria-label="الاسم" placeholder="الاسم" value={it.label} onChange={(e) => setItem(i, { label: e.target.value })} className={inputCls} />
            <input aria-label="المفتاح (لاتيني)" placeholder="key" dir="ltr" value={it.key} onChange={(e) => setItem(i, { key: e.target.value })} className={`${inputCls} text-left`} />
            <input aria-label="الوزن" placeholder="الوزن" inputMode="decimal" dir="ltr" value={it.weight} onChange={(e) => setItem(i, { weight: e.target.value as unknown as number })} className={`${inputCls} text-left`} />
            <input aria-label="الدرجة القصوى" placeholder="القصوى" inputMode="decimal" dir="ltr" value={it.max} onChange={(e) => setItem(i, { max: e.target.value as unknown as number })} className={`${inputCls} text-left`} />
            <button type="button" className={btnGhost} disabled={d.items.length <= 1} onClick={() => setD({ ...d, items: d.items.filter((_, x) => x !== i) })}>
              حذف
            </button>
          </div>
        ))}
        <button type="button" className={btnGhost} disabled={d.items.length >= 20} onClick={() => setD({ ...d, items: [...d.items, { key: '', label: '', weight: 0, max: 10 }] })}>
          إضافة بند
        </button>
      </fieldset>

      <div className="grid gap-3 sm:grid-cols-3">
        <Field label="خصم كل خطأ" htmlFor="t-mistake">
          <input id="t-mistake" inputMode="decimal" dir="ltr" value={d.mistake} onChange={(e) => setD({ ...d, mistake: e.target.value as unknown as number })} className={`${inputCls} text-left`} />
        </Field>
        <Field label="خصم كل تنبيه" htmlFor="t-hes">
          <input id="t-hes" inputMode="decimal" dir="ltr" value={d.hesitation} onChange={(e) => setD({ ...d, hesitation: e.target.value as unknown as number })} className={`${inputCls} text-left`} />
        </Field>
        <Field label="درجة النجاح" htmlFor="t-pass">
          <input id="t-pass" inputMode="decimal" dir="ltr" value={d.passMark} onChange={(e) => setD({ ...d, passMark: e.target.value as unknown as number })} className={`${inputCls} text-left`} />
        </Field>
      </div>

      <fieldset className="space-y-2">
        <legend className="mb-1 text-sm font-medium text-slate-700">التقديرات (الحد الأدنى للدرجة؛ يجب أن يوجد تقدير يبدأ من 0)</legend>
        {d.bands.map((b, i) => (
          <div key={i} className="flex flex-wrap items-center gap-2">
            <input aria-label="الحد الأدنى" inputMode="decimal" dir="ltr" value={b.min} onChange={(e) => setBand(i, { min: e.target.value as unknown as number })} className={`${inputCls} w-24 text-left`} />
            <input aria-label="اسم التقدير" value={b.label} onChange={(e) => setBand(i, { label: e.target.value })} className={`${inputCls} w-48`} />
            <button type="button" className={btnGhost} disabled={d.bands.length <= 1} onClick={() => setD({ ...d, bands: d.bands.filter((_, x) => x !== i) })}>
              حذف
            </button>
          </div>
        ))}
        <button type="button" className={btnGhost} disabled={d.bands.length >= 10} onClick={() => setD({ ...d, bands: [...d.bands, { min: 0, label: '' }] })}>
          إضافة تقدير
        </button>
      </fieldset>

      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" className={btnPrimary} disabled={busy || !ready}>
          {busy ? 'جارٍ الحفظ…' : d.lockName ? 'حفظ إصدار جديد' : 'حفظ القالب'}
        </button>
        {error ? <Notice kind="error">{error}</Notice> : null}
        {done ? <Notice kind="success">{done}</Notice> : null}
      </div>
    </form>
  );
}
