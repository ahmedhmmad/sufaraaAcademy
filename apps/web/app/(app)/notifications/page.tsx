import Link from 'next/link';
import { Card, Empty, PageHeader } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import { UnreadNotification } from './UnreadNotification';
import { MarkAllRead } from './MarkAllRead';

interface Notification {
  id: string;
  title: string;
  body: string | null;
  link: string | null;
  read_at: string | null;
  created_at: string;
}

/** الإشعارات داخل التطبيق (D85): آخر 100 إشعار، وغير المقروء مميَّز */
export default async function NotificationsPage() {
  const { supabase } = await requireSession();
  const { data, error } = await supabase.rpc('my_notifications', { p_limit: 100 });
  if (error) throw new Error(error.message);
  const list = (data ?? []) as Notification[];
  const unread = list.filter((n) => !n.read_at).length;

  return (
    <>
      <PageHeader title="الإشعارات" subtitle="الطلبيات التي بانتظار اعتمادك، والقرارات على طلباتك" actions={unread ? <MarkAllRead /> : null} />
      <Card>
        {list.length ? (
          <ul className="divide-y divide-line">
            {list.map((n) => {
              const inner = (
                <>
                  <span className="flex flex-wrap items-center gap-2">
                    {!n.read_at ? <span className="h-2 w-2 rounded-full bg-gold" aria-label="غير مقروء" /> : null}
                    <b className={n.read_at ? 'text-ink-muted' : 'text-navy'}>{n.title}</b>
                    <span className="text-xs text-ink-muted">{new Date(n.created_at).toLocaleString('ar-EG', { dateStyle: 'medium', timeStyle: 'short' })}</span>
                  </span>
                  {n.body ? <span className="mt-1 block text-sm text-ink-muted">{n.body}</span> : null}
                </>
              );
              return (
                <li key={n.id} className={n.read_at ? '' : 'bg-gold-soft/50'}>
                  {!n.read_at ? (
                    <UnreadNotification id={n.id} href={n.link}>{inner}</UnreadNotification>
                  ) : n.link ? (
                    <Link href={n.link} className="block px-3 py-3 hover:bg-navy-50/60">
                      {inner}
                    </Link>
                  ) : (
                    <div className="px-3 py-3">{inner}</div>
                  )}
                </li>
              );
            })}
          </ul>
        ) : (
          <Empty>لا إشعارات بعد.</Empty>
        )}
      </Card>
    </>
  );
}
