'use client';

import Link from 'next/link';
import { usePathname, useRouter } from 'next/navigation';
import { useEffect, useRef, useState } from 'react';
import { rpc } from '@/lib/client-api';

interface Signal {
  unread: number;
  latest: string | null;
}

const INTERVAL_MS = 8000;

/**
 * تحديث حي للمراسلات دون إعادة تحميل: استعلام خفيف كل بضع ثوانٍ (يتوقف والتبويب مخفي، ويُستأنف فوراً عند العودة)،
 * وإن تغيّرت الإشارة (وصلت رسالة) تُحدَّث بيانات الصفحة وعدّاد القائمة، وتظهر إشعار صغير خارج شاشة المراسلات.
 */
export function LiveMessages() {
  const router = useRouter();
  const pathname = usePathname();
  const last = useRef<string | null>(null);
  const lastUnread = useRef<number | null>(null);
  const onMessages = useRef(false);
  const [toast, setToast] = useState(false);
  onMessages.current = pathname.startsWith('/correspondence');

  useEffect(() => {
    let stopped = false;
    let timer: ReturnType<typeof setTimeout> | undefined;

    async function tick() {
      if (stopped) return;
      if (document.visibilityState === 'visible') {
        const r = await rpc<Signal>('messages_signal');
        if (r.ok && !stopped) {
          const sig = `${r.data.unread}|${r.data.latest ?? ''}`;
          if (last.current !== null && sig !== last.current) {
            router.refresh();
            if (!onMessages.current && lastUnread.current !== null && r.data.unread > lastUnread.current) {
              setToast(true);
              setTimeout(() => setToast(false), 6000);
            }
          }
          last.current = sig;
          lastUnread.current = r.data.unread;
        }
      }
      timer = setTimeout(tick, INTERVAL_MS);
    }
    const onVisible = () => {
      if (document.visibilityState === 'visible') {
        clearTimeout(timer);
        void tick();
      }
    };
    void tick();
    document.addEventListener('visibilitychange', onVisible);
    return () => {
      stopped = true;
      clearTimeout(timer);
      document.removeEventListener('visibilitychange', onVisible);
    };
  }, [router]);

  return toast ? (
    <Link href="/correspondence" onClick={() => setToast(false)} role="status" className="fixed bottom-6 start-6 z-50 flex items-center gap-3 rounded-xl bg-primary px-5 py-3 text-sm font-bold text-white shadow-lift">
      <span className="h-2 w-2 rounded-full bg-gold" aria-hidden="true" />
      وصلتك رسالة جديدة
    </Link>
  ) : null;
}
