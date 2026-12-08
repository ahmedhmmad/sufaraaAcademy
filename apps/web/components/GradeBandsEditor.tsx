'use client';

// محرّر التقديرات (الحد الأدنى + الاسم) المشترك بين قوالب التقييم وقالب اختبار البرنامج
import { btnGhost, inputCls } from '@/components/ui';
import type { GradeBand } from '@/lib/grade-bands';

export function GradeBandsEditor({ bands, onChange }: { bands: GradeBand[]; onChange: (bands: GradeBand[]) => void }) {
  const setBand = (idx: number, patch: Partial<GradeBand>) => onChange(bands.map((b, i) => (i === idx ? { ...b, ...patch } : b)));
  return (
    <fieldset className="space-y-2">
      <legend className="mb-1 text-sm font-medium text-ink">التقديرات (الحد الأدنى للدرجة؛ يجب أن يوجد تقدير يبدأ من 0)</legend>
      {bands.map((b, i) => (
        <div key={i} className="flex flex-wrap items-center gap-2">
          <input aria-label="الحد الأدنى" inputMode="decimal" dir="ltr" value={b.min} onChange={(e) => setBand(i, { min: e.target.value as unknown as number })} className={`${inputCls} w-24 text-left`} />
          <input aria-label="اسم التقدير" value={b.label} onChange={(e) => setBand(i, { label: e.target.value })} className={`${inputCls} w-48`} />
          <button type="button" className={btnGhost} disabled={bands.length <= 1} onClick={() => onChange(bands.filter((_, x) => x !== i))}>
            حذف
          </button>
        </div>
      ))}
      <button type="button" className={btnGhost} disabled={bands.length >= 10} onClick={() => onChange([...bands, { min: 0, label: '' }])}>
        إضافة تقدير
      </button>
    </fieldset>
  );
}
