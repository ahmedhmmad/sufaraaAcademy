'use client';

import { btnGhost } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function MarkAllRead() {
  const { busy, ready, run } = useAction();
  return (
    <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => run(() => rpc('mark_notifications_read', { p_ids: null }))}>
      تعليم الكل مقروءاً
    </button>
  );
}
