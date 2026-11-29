'use client';

import { useEffect, useRef } from 'react';
import { useRouter, useSearchParams } from 'next/navigation';

// Show the prefetched board immediately, then reconcile changes made elsewhere.
export function RefreshOnSwitch() {
  const query = useSearchParams();
  const selection = `${query.get('date') ?? ''}/${query.get('circle') ?? ''}`;
  const previous = useRef(selection);
  const router = useRouter();
  useEffect(() => {
    if (previous.current === selection) return;
    previous.current = selection;
    router.refresh();
  }, [router, selection]);
  return null;
}
