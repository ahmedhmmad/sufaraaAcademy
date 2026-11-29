'use client';

import { useEffect, useRef } from 'react';
import { useRouter } from 'next/navigation';

// Reconcile an older prefetch when opened, without discarding freshly loaded
// neighboring boards during quick switches. Saves still refresh immediately.
export function RefreshOnSwitch({ fetchedAt }: { fetchedAt: number }) {
  const checked = useRef(false);
  const router = useRouter();
  useEffect(() => {
    if (checked.current) return;
    checked.current = true;
    if (Math.abs(Date.now() - fetchedAt) > 5000) router.refresh();
  }, [router, fetchedAt]);
  return null;
}
