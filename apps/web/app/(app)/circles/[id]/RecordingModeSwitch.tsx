'use client';

import { Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

const OPTIONS: [string, string][] = [
  ['daily', 'رصد يومي'],
  ['weekly', 'رصد أسبوعي'],
];

/**
 * وضع الرصد (spec/101، D245): يومي (كل يوم انعقاد) أو أسبوعي (سجل واحد لكل طالب كل 7 أيام).
 * للإدارة بصلاحية `circles.recording_mode`؛ والتحويل يسري من اليوم ولا يمس السجلات السابقة.
 */
export function RecordingModeSwitch({ circleId, mode }: { circleId: string; mode: string }) {
  const { busy, error, ready, run } = useAction();
  return (
    <div className="space-y-1.5">
      <div className="inline-flex overflow-hidden rounded-xl border border-white/30 bg-white/10" role="radiogroup" aria-label="وضع الرصد">
        {OPTIONS.map(([value, label]) => (
          <button
            key={value}
            type="button"
            role="radio"
            aria-checked={mode === value}
            disabled={busy || !ready}
            onClick={() => {
              if (mode === value) return;
              const msg =
                value === 'weekly'
                  ? 'تحويل الرصد إلى أسبوعي؟ يسجّل المعلم مرة كل أسبوع: أيام الحضور والغياب والإنجاز بالمدى.'
                  : 'إعادة الرصد إلى يومي؟ يعود المعلم للتسجيل في كل يوم انعقاد.';
              if (window.confirm(msg)) run(() => rpc('set_circle_recording_mode', { p_circle: circleId, p_mode: value }));
            }}
            className={`h-11 min-w-[6rem] px-4 text-sm font-bold transition first:border-e first:border-white/30 disabled:opacity-60 ${mode === value ? 'bg-gold-gradient text-navy-900' : 'text-white hover:bg-white/10'}`}
          >
            {label}
          </button>
        ))}
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}
    </div>
  );
}
