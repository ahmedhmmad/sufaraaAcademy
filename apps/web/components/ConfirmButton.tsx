'use client';

import { useState } from 'react';
import { btnDanger, btnGhost } from '@/components/ui';
import type { Result } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

/** زر بخطوتين (بدون نوافذ المتصفح المنبثقة): "إنهاء" ثم "تأكيد". يعرض الخطأ بالعربية إن فشل. */
export function ConfirmButton({
  label,
  confirmLabel = 'تأكيد',
  action,
  tone = 'danger',
}: {
  label: string;
  confirmLabel?: string;
  action: () => Promise<Result<unknown>>;
  tone?: 'danger' | 'ghost';
}) {
  const { busy, error, ready, run } = useAction();
  const [armed, setArmed] = useState(false);
  const cls = tone === 'danger' ? btnDanger : btnGhost;

  if (!armed) {
    return (
      <button type="button" className={cls} disabled={!ready} onClick={() => setArmed(true)}>
        {label}
      </button>
    );
  }
  return (
    <span className="inline-flex flex-wrap items-center gap-1.5">
      <button
        type="button"
        className={cls}
        disabled={busy}
        onClick={async () => {
          const ok = await run(action);
          if (ok !== null) setArmed(false);
        }}
      >
        {busy ? 'جارٍ التنفيذ…' : confirmLabel}
      </button>
      <button type="button" className={btnGhost} disabled={busy} onClick={() => setArmed(false)}>
        تراجع
      </button>
      {error ? <span role="alert" className="text-xs text-red-700">{error}</span> : null}
    </span>
  );
}
