'use client';

import { useState } from 'react';
import { btnPrimary, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

const TEMPLATES = [
  { id: 'classic', title: 'القالب الكلاسيكي', note: 'الشكل الحالي: قائمة جانبية زرقاء، أزرار كحلية، خلفية ورقية فاتحة.', side: 'linear-gradient(170deg,#284a94,#1b3571)', brand: '#0f2352', paper: '#fbfaf6' },
  { id: 'figma', title: 'قالب Figma الجديد', note: 'قائمة جانبية كحلية داكنة بنقش خفيف، أزرار ذهبية، بنرات خضراء، خلفية كريمية.', side: 'linear-gradient(180deg,#0e1d4d,#0a1740)', brand: '#c9972b', paper: '#f6f4ed' },
] as const;

export function TemplateForm({ current }: { current: string }) {
  const { busy, error, done, ready, run } = useAction();
  const [choice, setChoice] = useState(current);
  return (
    <form
      className="space-y-4"
      onSubmit={(e) => {
        e.preventDefault();
        void run(() => rpc('set_ui_template', { p_template: choice }), { success: 'حُفظ القالب' });
      }}
    >
      <div className="grid gap-3 sm:grid-cols-2" role="radiogroup" aria-label="قالب التصميم">
        {TEMPLATES.map((t) => (
          <label key={t.id} className={`cursor-pointer rounded-2xl border-2 p-3 transition ${choice === t.id ? 'border-gold bg-gold-50' : 'border-line bg-white hover:border-gold/50'}`}>
            <input type="radio" name="template" value={t.id} checked={choice === t.id} onChange={() => setChoice(t.id)} className="sr-only" />
            {/* معاينة مصغَّرة بالألوان فقط (لا صور) */}
            <div className="mb-3 flex h-24 overflow-hidden rounded-xl border border-line" style={{ background: t.paper }} aria-hidden="true">
              <div className="w-1/5" style={{ background: t.side }} />
              <div className="flex-1 space-y-1.5 p-2">
                <div className="h-6 rounded-md" style={{ background: t.id === 'figma' ? 'linear-gradient(135deg,#0f6048,#0b4d3b)' : 'linear-gradient(170deg,#284a94,#1b3571)' }} />
                <div className="flex gap-1.5">
                  <div className="h-5 flex-1 rounded bg-white" />
                  <div className="h-5 flex-1 rounded bg-white" />
                </div>
                <div className="h-3 w-1/3 rounded" style={{ background: t.brand }} />
              </div>
            </div>
            <div className="flex items-center justify-between gap-2">
              <span className="font-bold text-primary-container">{t.title}</span>
              {current === t.id ? <span className="rounded-full bg-ok-bg px-2 py-0.5 text-xs font-bold text-ok-fg">المعتمد حالياً</span> : null}
            </div>
            <p className="mt-1 text-xs leading-6 text-ink-muted">{t.note}</p>
          </label>
        ))}
      </div>
      <button type="submit" className={btnPrimary} disabled={busy || !ready || choice === current}>
        {busy ? 'جارٍ الحفظ…' : 'اعتماد القالب'}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : null}
      {done ? <Notice kind="success">{done}</Notice> : null}
    </form>
  );
}
