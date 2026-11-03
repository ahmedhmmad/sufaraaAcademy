'use client';

import Link from 'next/link';
import { usePathname, useRouter } from 'next/navigation';
import { useEffect, useRef, useState } from 'react';
import { rpc } from '@/lib/client-api';
import { createSupabaseBrowser } from '@/lib/supabase/client';

interface Signal {
  unread: number;
  latest: string | null;
  notifications?: number;
  notif_latest?: string | null;
}

// 6-2 (D97): الإشارة الحية من Realtime هي الأصل، والاستطلاع احتياط بفاصل أطول إن انقطع الاتصال الحي
const INTERVAL_MS = 30000;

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
  const lastNotif = useRef<number | null>(null);
  const [toast, setToast] = useState<null | 'message' | 'notification'>(null);
  onMessages.current = pathname.startsWith('/correspondence');

  useEffect(() => {
    let stopped = false;
    let timer: ReturnType<typeof setTimeout> | undefined;

    async function tick() {
      if (stopped) return;
      if (document.visibilityState === 'visible') {
        const r = await rpc<Signal>('messages_signal');
        if (r.ok && !stopped) {
          const notif = r.data.notifications ?? 0;
          const sig = `${r.data.unread}|${r.data.latest ?? ''}|${notif}|${r.data.notif_latest ?? ''}`;
          if (last.current !== null && sig !== last.current) {
            router.refresh();
            // D85: إشعار جديد (طلبية بانتظار الاعتماد أو قرار عليها)، أو رسالة جديدة خارج شاشة المراسلات
            const newNotif = lastNotif.current !== null && notif > lastNotif.current;
            const newMsg = !onMessages.current && lastUnread.current !== null && r.data.unread > lastUnread.current;
            if (newNotif || newMsg) {
              setToast(newNotif ? 'notification' : 'message');
              setTimeout(() => setToast(null), 6000);
            }
          }
          last.current = sig;
          lastUnread.current = r.data.unread;
          lastNotif.current = notif;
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

    const supabase = createSupabaseBrowser();
    let channel: ReturnType<typeof supabase.channel> | undefined;
    void supabase.auth.getUser().then(({ data }) => {
      const uid = data.user?.id;
      if (!uid || stopped) return;
      channel = supabase
        .channel(`signal:${uid}`)
        .on('postgres_changes', { event: '*', schema: 'public', table: 'user_signals', filter: `user_id=eq.${uid}` }, () => {
          clearTimeout(timer);
          void tick();
        })
        .subscribe();
    });

    return () => {
      stopped = true;
      if (channel) void supabase.removeChannel(channel);
      clearTimeout(timer);
      document.removeEventListener('visibilitychange', onVisible);
    };
  }, [router]);

  return toast ? (
    <Link href={toast === 'notification' ? '/notifications' : '/correspondence'} onClick={() => setToast(null)} role="status" className="fixed bottom-6 start-6 z-50 flex items-center gap-3 rounded-xl bg-primary px-5 py-3 text-sm font-bold text-white shadow-lift">
      <span className="h-2 w-2 rounded-full bg-gold" aria-hidden="true" />
      {toast === 'notification' ? 'وصلك إشعار جديد' : 'وصلتك رسالة جديدة'}
    </Link>
  ) : null;
}
