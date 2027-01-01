'use client';

import { useRouter } from 'next/navigation';
import { useEffect, useRef } from 'react';
import { recordingDay } from '@/lib/recording-day';

/**
 * يثبّت يوم الجلسة في الرابط (`date` مع `on`) إن فُتحت الشاشة بلا تاريخ، فلا ينقلها منتصف الليل إلى اليوم التالي،
 * ويحدّث الشاشة حين يبدأ يوم رصد جديد (4:00 فجراً)، ما لم يكن فيها مدخلات لم تُحفظ.
 */
export function SessionDayKeeper({ date, on }: { date: string; on: string }) {
  const router = useRouter();
  const opened = useRef(on);
  useEffect(() => {
    // بعد دورة: تأثيرات الأبناء تسبق متابعة Next لـhistory، فتغيير أبكر لا يراه router.refresh
    const timer = setTimeout(() => {
      const url = new URL(window.location.href);
      const linked = url.searchParams.get('on');
      if (url.searchParams.has('date') && (!linked || linked === on)) return;
      url.searchParams.set('date', date);
      url.searchParams.set('on', on);
      window.history.replaceState(null, '', url.pathname + url.search);
    }, 0);
    return () => clearTimeout(timer);
  }, [date, on]);
  useEffect(() => {
    const check = () => {
      const current = recordingDay();
      if (document.visibilityState !== 'visible' || current === opened.current || document.querySelector('[data-unsaved]')) return;
      opened.current = current;
      router.refresh();
    };
    const timer = setInterval(check, 60_000);
    document.addEventListener('visibilitychange', check);
    return () => {
      clearInterval(timer);
      document.removeEventListener('visibilitychange', check);
    };
  }, [router]);
  return null;
}
