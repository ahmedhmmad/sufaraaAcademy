'use client';

import { useActionState, useState } from 'react';
import { btnDanger, btnGhost, btnPrimary, inputCls } from '@/components/ui';
import type { CourseOffer } from '@/lib/learning-catalog';
import { saveCatalogOffer } from './actions';

export type OfferRow = { id: string; code: string; title: string; draft: CourseOffer | null; published: boolean; has_changes: boolean; version: number };

const textArea = 'min-h-24 w-full rounded-xl border border-line bg-white p-3 text-sm text-ink focus:border-gold focus:outline-none';

export function OfferForm({ offer }: { offer: OfferRow }) {
  const [result, submit, pending] = useActionState(saveCatalogOffer, { ok: false, message: '' });
  const draft = offer.draft;
  const [pricing, setPricing] = useState<CourseOffer['pricing']>(draft?.pricing ?? 'free');
  const [fields, setFields] = useState({
    language: draft?.language ?? 'ar', mode: draft?.mode ?? 'live',
    amount: String(draft?.amount ?? ''), currency: draft?.currency ?? '',
    description_ar: draft?.description_ar ?? '', outline_ar: draft?.outline_ar ?? '',
    title_en: draft?.title_en ?? '', description_en: draft?.description_en ?? '', outline_en: draft?.outline_en ?? '',
  });
  const bind = (name: keyof typeof fields) => ({
    name, value: fields[name],
    onChange: (event: React.ChangeEvent<HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement>) => {
      const value = event.target.value;
      setFields((current) => ({ ...current, [name]: value }));
    },
  });
  return (
    <form action={submit} className="space-y-5">
      <input type="hidden" name="program" value={offer.id} />
      <input type="hidden" name="version" value={offer.version} />
      <div className="grid gap-3 sm:grid-cols-3">
        <label className="block text-sm font-bold">لغة التدريس
          <select className={inputCls} {...bind('language')}>
            <option value="ar">العربية</option><option value="en">الإنجليزية</option><option value="both">العربية والإنجليزية</option>
          </select>
        </label>
        <label className="block text-sm font-bold">طريقة التعلّم
          <select className={inputCls} {...bind('mode')}>
            <option value="live">لقاءات مباشرة</option><option value="self">تعلّم ذاتي</option><option value="mixed">تعلّم ذاتي ولقاءات</option>
          </select>
        </label>
        <label className="block text-sm font-bold">الاشتراك
          <select className={inputCls} name="pricing" value={pricing} onChange={(event) => setPricing(event.target.value as CourseOffer['pricing'])}>
            <option value="free">مجاني</option><option value="monthly">مدفوع شهريًا</option>
          </select>
        </label>
        {pricing === 'monthly' && <>
          <label className="block text-sm font-bold">السعر الشهري<input className={inputCls} type="number" min="0.01" max="999999.99" step="0.01" {...bind('amount')} /></label>
          <label className="block text-sm font-bold">العملة
            <select className={inputCls} {...bind('currency')}>
              <option value="">اختر العملة</option>
              {['EGP','USD','EUR','GBP','SAR','AED'].map((item) => <option key={item} value={item}>{item}</option>)}
            </select>
          </label>
        </>}
      </div>
      <div className="grid gap-3 md:grid-cols-2">
        <label className="block text-sm font-bold">وصف الدورة<textarea className={textArea} maxLength={2500} {...bind('description_ar')} /></label>
        <label className="block text-sm font-bold">محاور الدورة<textarea className={textArea} maxLength={4500} {...bind('outline_ar')} /></label>
      </div>
      <details className="rounded-xl border border-line p-3" open={Boolean(draft?.title_en)}>
        <summary className="cursor-pointer text-sm font-bold text-navy">الترجمة الإنجليزية</summary>
        <div className="mt-3 grid gap-3 md:grid-cols-2">
          <label className="block text-sm font-bold md:col-span-2">اسم الدورة بالإنجليزية<input className={inputCls} dir="ltr" maxLength={160} {...bind('title_en')} /></label>
          <label className="block text-sm font-bold">الوصف بالإنجليزية<textarea className={textArea} dir="ltr" maxLength={2500} {...bind('description_en')} /></label>
          <label className="block text-sm font-bold">المحاور بالإنجليزية<textarea className={textArea} dir="ltr" maxLength={4500} {...bind('outline_en')} /></label>
        </div>
      </details>
      <div className="flex flex-wrap gap-2">
        <button className={btnGhost} name="operation" value="save" disabled={pending}>حفظ المسوّدة</button>
        <button className={btnPrimary} name="operation" value="publish" disabled={pending}>{offer.published ? 'نشر التحديث' : 'نشر في الكتالوج'}</button>
        {offer.published && <button className={btnDanger} name="operation" value="withdraw" formNoValidate disabled={pending}>إيقاف النشر</button>}
      </div>
      {result.message && <p role="status" className={result.ok ? 'text-sm text-ok-fg' : 'text-sm text-bad-fg'}>{result.message}</p>}
    </form>
  );
}
