'use client';

import { useRouter } from 'next/navigation';
import { useState, type FormEvent } from 'react';
import { btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { GradeBandsEditor } from '@/components/GradeBandsEditor';
import { DEFAULT_BANDS, type GradeBand } from '@/lib/grade-bands';

interface Item {
  key: string;
  label: string;
  weight: number;
  max: number;
}
type Band = GradeBand;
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
  bands: DEFAULT_BANDS,
};

export function TemplateForm({ initial }: { initial?: TemplateDraft }) {
  const router = useRouter();
  const { busy, error, done, ready, run } = useAction();
  const [d, setD] = useState<TemplateDraft>(initial ?? DEFAULT);
  const sum = d.items.reduce((s, i) => s + (Number(i.weight) || 0), 0);

  const setItem = (idx: number, patch: Partial<Item>) => setD({ ...d, items: d.items.map((it, i) => (i === idx ? { ...it, ...patch } : it)) });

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
        <legend className="mb-1 text-sm font-medium text-ink">
          بنود التقييم <span className={sum === 100 ? 'text-ok-fg' : 'text-bad-fg'}>(مجموع الأوزان: {sum} من 100)</span>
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

      <GradeBandsEditor bands={d.bands} onChange={(bands) => setD({ ...d, bands })} />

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
