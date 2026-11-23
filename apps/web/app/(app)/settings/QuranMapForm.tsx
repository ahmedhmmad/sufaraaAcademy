'use client';

// عرض «المحفوظ قبل الالتحاق» في خريطة المصحف (D161، spec/66 ق-4): بلون مستقل، أو كأنه مؤكَّد.
import { useState } from 'react';
import { btnPrimary } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function QuranMapForm({ initial }: { initial: 'distinct' | 'confirmed' }) {
  const [v, setV] = useState(initial);
  const { busy, error, done, ready, run } = useAction();
  return (
    <form
      className="space-y-3"
      onSubmit={(e) => {
        e.preventDefault();
        void run(() => rpc('set_quran_map_settings', { p_previous_style: v }), { success: 'حُفظ الإعداد' });
      }}
    >
      {(
        [
          ['distinct', 'لون مستقل «محفوظ سابقاً»', 'يُميَّز عمّا أتمّه الطالب في الأكاديمية'],
          ['confirmed', 'كأنه مؤكَّد', 'بلون الأجزاء المؤكَّد إتمامها نفسه'],
        ] as const
      ).map(([k, label, hint]) => (
        <label key={k} className="flex items-start gap-2 text-sm">
          <input type="radio" name="previous_style" className="mt-1 h-4 w-4 accent-gold" checked={v === k} onChange={() => setV(k)} />
          <span>
            <b className="text-navy">{label}</b>
            <span className="block text-xs text-ink-muted">{hint}</span>
          </span>
        </label>
      ))}
      {error ? <p role="alert" className="text-sm font-bold text-bad-fg">{error}</p> : done ? <p className="text-sm font-bold text-ok-fg">{done}</p> : null}
      <button type="submit" className={btnPrimary} disabled={busy || !ready}>
        {busy ? 'جارٍ الحفظ…' : 'حفظ'}
      </button>
    </form>
  );
}
