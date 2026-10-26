'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import type { Result } from './client-api';
import { useHydrated } from '@/components/useHydrated';

/**
 * حالة إرسال موحدة للنماذج: انشغال، وخطأ بالعربية، ونجاح. تُحدِّث بيانات الصفحة (router.refresh) بعد النجاح.
 * `ready` يمنع الإرسال قبل اكتمال تحميل الصفحة (يتجنب الإرسال النصي GET، انظر N12).
 */
export function useAction() {
  const router = useRouter();
  const ready = useHydrated();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [done, setDone] = useState<string | null>(null);

  async function run<T>(fn: () => Promise<Result<T>>, opts: { success?: string; onOk?: (data: T) => void; refresh?: boolean } = {}) {
    setBusy(true);
    setError(null);
    setDone(null);
    try {
      const res = await fn();
      if (!res.ok) {
        setError(res.message);
        return null;
      }
      if (opts.success) setDone(opts.success);
      opts.onOk?.(res.data);
      if (opts.refresh !== false) router.refresh();
      return res.data;
    } finally {
      setBusy(false);
    }
  }

  return { busy, error, done, ready, run, setError, setDone };
}
