'use client';

import { useEffect, useRef, type ReactNode } from 'react';
import { Icon } from '@/components/icons';

const iconBtn = 'inline-grid h-11 w-11 shrink-0 place-items-center rounded-lg text-navy hover:bg-navy-50';

/** نافذة القوائم (الطاقم والمراكز): وسط الشاشة، ولوحة سفلية على الجوال، أو جانبية بـ side. `locked` لا تُغلق إلا من داخلها */
export function Modal({ title, side = false, locked = false, close, children }: { title: string; side?: boolean; locked?: boolean; close: () => void; children: ReactNode }) {
  const ref = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const dialog = ref.current;
    const previous = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    const overflow = document.body.style.overflow;
    dialog?.showModal();
    document.body.style.overflow = 'hidden';
    return () => {
      dialog?.close();
      document.body.style.overflow = overflow;
      if (previous?.isConnected) previous.focus({ preventScroll: true });
    };
  }, []);
  const place = side
    ? 'inset-y-0 left-0 right-auto m-0 h-dvh max-h-none w-[420px] max-w-full rounded-s-2xl'
    : 'inset-x-0 bottom-0 top-auto mx-auto mb-0 w-full max-w-full rounded-t-2xl sm:inset-0 sm:m-auto sm:w-[calc(100%-32px)] sm:max-w-md sm:rounded-2xl';
  return (
    <dialog ref={ref} dir="rtl" aria-label={title} onCancel={(e) => { e.preventDefault(); if (!locked) close(); }}
      // Chrome يغلق النافذة عند Esc الثانية ولو مُنع: المقفلة تُفتح من جديد
      onClose={() => { if (ref.current?.open) return; if (locked) ref.current?.showModal(); else close(); }}
      onClick={(e) => { if (e.target === e.currentTarget && !locked) close(); }}
      className={`fixed overflow-y-auto border border-line bg-white p-0 text-ink shadow-lift backdrop:bg-navy-900/40 ${place}`}>
      <div className="min-h-full">
        <div className="sticky top-0 z-10 flex items-center justify-between gap-2 border-b border-line bg-white px-5 py-2">
          <h2 className="text-lg font-extrabold text-navy">{title}</h2>
          {locked ? null : <button type="button" onClick={close} className={iconBtn} aria-label="إغلاق">{Icon.close('h-5 w-5')}</button>}
        </div>
        <div className="p-5">{children}</div>
      </div>
    </dialog>
  );
}
