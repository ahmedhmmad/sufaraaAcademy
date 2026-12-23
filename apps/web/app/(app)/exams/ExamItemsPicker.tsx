'use client';

import { btnGhost, inputCls } from '@/components/ui';
import { itemsError, itemsTotal, MAX_ITEMS, type ExamItemDraft, type ExamItemsMode } from '@/lib/course-exam-items';

/** درجة اختبار الدورة (spec/120): من 100 مباشرة، أو بنود بدرجاتها العظمى مجموعها 100 */
export function ExamItemsPicker({ mode, onMode, items, onItems }: { mode: ExamItemsMode; onMode: (m: ExamItemsMode) => void; items: ExamItemDraft[]; onItems: (i: ExamItemDraft[]) => void }) {
  const total = itemsTotal(items);
  const error = itemsError(items);
  const patch = (i: number, p: Partial<ExamItemDraft>) => onItems(items.map((x, k) => (k === i ? { ...x, ...p } : x)));
  return (
    <fieldset className="space-y-3">
      <legend className="text-sm font-medium text-ink">درجة الاختبار</legend>
      <div className="flex flex-wrap gap-4 text-sm">
        <label className="inline-flex items-center gap-1.5">
          <input type="radio" name="exam-items-mode" checked={mode === 'full'} onChange={() => onMode('full')} /> درجة واحدة من 100
        </label>
        <label className="inline-flex items-center gap-1.5">
          <input type="radio" name="exam-items-mode" checked={mode === 'items'} onChange={() => onMode('items')} /> تقسيم الدرجة على بنود
        </label>
      </div>
      {mode === 'items' ? (
        <div className="space-y-2 rounded-lg border border-line p-3">
          <div className="grid grid-cols-[1fr_7rem_auto] gap-2 text-xs font-bold text-gold-700">
            <span>البند</span>
            <span>الدرجة العظمى</span>
            <span className="w-14" />
          </div>
          {items.map((it, i) => (
            <div key={i} className="grid grid-cols-[1fr_7rem_auto] items-center gap-2">
              <input aria-label={`اسم البند ${i + 1}`} maxLength={60} value={it.label} onChange={(e) => patch(i, { label: e.target.value })} className={inputCls} />
              <input aria-label={`الدرجة العظمى للبند ${i + 1}`} inputMode="decimal" dir="ltr" value={it.max} onChange={(e) => patch(i, { max: e.target.value })} className={`${inputCls} text-left`} />
              <button type="button" className="w-14 text-sm text-bad-fg hover:underline disabled:opacity-40" disabled={items.length <= 1} onClick={() => onItems(items.filter((_, k) => k !== i))}>
                حذف
              </button>
            </div>
          ))}
          <div className="flex flex-wrap items-center justify-between gap-2 pt-1">
            <button type="button" className={btnGhost} disabled={items.length >= MAX_ITEMS} onClick={() => onItems([...items, { label: '', max: '' }])}>
              إضافة بند
            </button>
            <span className="text-sm">
              <span className="font-bold text-gold-700">المجموع : </span>
              <span className={`font-bold tabular-nums ${total === 100 ? 'text-ok-fg' : 'text-bad-fg'}`}>{total} من 100</span>
            </span>
          </div>
          {error ? <p className="text-xs text-bad-fg">{error}</p> : null}
        </div>
      ) : null}
      <p className="text-xs text-ink-muted">النجاح من 60. التقدير: ممتاز مرتفع 95، ممتاز 90، جيد جداً مرتفع 85، جيد جداً 80، جيد مرتفع 75، جيد 70، مقبول 60.</p>
    </fieldset>
  );
}
