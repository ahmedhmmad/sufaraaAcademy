'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import type { MouseEvent, ReactNode } from 'react';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export function UnreadNotification({ id, href, children }: { id: string; href: string | null; children: ReactNode }) {
  const router = useRouter();
  const { busy, error, run } = useAction();

  function markRead(navigate: boolean) {
    if (busy) return;
    void run(() => rpc('mark_notifications_read', { p_ids: [id] }), {
      onOk: () => {
        if (navigate && href) router.push(href);
      },
    });
  }

  function open(event: MouseEvent<HTMLAnchorElement>) {
    const newTab = event.metaKey || event.ctrlKey || event.shiftKey || event.altKey;
    if (!newTab) event.preventDefault();
    markRead(!newTab);
  }

  const style = 'block w-full px-3 py-3 text-start hover:bg-navy-50/60';
  return (
    <>
      {href ? (
        <Link href={href} className={style} aria-busy={busy} onClick={open}
          onAuxClick={event => { if (event.button === 1) markRead(false); }}>
          {children}
        </Link>
      ) : (
        <button type="button" className={style} disabled={busy} onClick={() => markRead(false)}>
          {children}
        </button>
      )}
      {error ? <p role="alert" className="px-3 pb-2 text-sm text-bad-fg">{error}</p> : null}
    </>
  );
}
