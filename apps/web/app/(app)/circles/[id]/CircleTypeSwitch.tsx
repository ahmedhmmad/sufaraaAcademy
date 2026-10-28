'use client';

import { Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/**
 * تصنيف الحلقة: مفتاح تبديل بمربعين (تحفيظ | دورة)؛ الضغط على المربع الآخر يغيّر التصنيف فوراً ويتبعه النظام
 * (شاشات الرصد والتقييم). تصنيف الحلقة يُدار من «برامج الأكاديمية» فقط. القيود (أعمال حفظ، اختبارات) تُفرض في الخادم وتظهر رسالتها هنا.
 */
export function CircleTypeSwitch({ circleId, type }: { circleId: string; type: string }) {
  const { busy, error, ready, run } = useAction();
  const options: [string, string][] = [
    ['hifz', 'تحفيظ'],
    ['course', 'دورة'],
  ];
  return (
    <div className="space-y-1.5">
      <div className="inline-flex overflow-hidden rounded-xl border-[1.5px] border-line bg-white" role="radiogroup" aria-label="تصنيف الحلقة">
        {options.map(([value, label]) => (
          <button
            key={value}
            type="button"
            role="radio"
            aria-checked={type === value}
            disabled={busy || !ready}
            onClick={() => (type === value ? undefined : run(() => rpc('set_circle_type', { p_circle: circleId, p_type: value })))}
            className={`h-9 min-w-[4.5rem] px-4 text-sm font-bold transition first:border-e disabled:opacity-60 ${type === value ? 'bg-primary-container text-white' : 'text-ink-muted hover:bg-navy-50'} border-line`}
          >
            {label}
          </button>
        ))}
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
