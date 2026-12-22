import Link from 'next/link';
import { Card, Empty } from '@/components/ui';
import { ListHeader, primaryLink } from '@/components/ListKit';
import { TabBar } from '@/components/PageKit';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { ComposeForm, ReplyForm } from './Messenger';

interface Conv {
  id: string;
  subject: string | null;
  last_message_at: string;
  last_body: string;
  last_sender: string | null;
  unread: number;
  participants: string[];
}
interface Thread {
  id: string;
  subject: string | null;
  participants: { id: string; name: string }[];
  messages: { id: string; sender_id: string; sender: string; body: string; created_at: string }[];
}

const when = (iso: string) => new Date(iso).toLocaleString('ar-EG', { dateStyle: 'medium', timeStyle: 'short' });

/** المراسلات الداخلية: بين مستخدمي النظام بحسب صلاحيات الدور (لا بريد خارجي) */
export default async function MessagesPage({ searchParams }: { searchParams: Promise<{ c?: string; new?: string; f?: string }> }) {
  const sp = await searchParams;
  const { supabase, me, viewAs } = await requireSession();
  // «عرض ك» (spec/118): الرسائل الخاصة لا تُقرأ بلا موافقة اثنين (D22)؛ والقاعدة لا ترجعها أصلاً
  if (viewAs) {
    return (
      <>
        <div className="mb-5"><ListHeader title="الرسائل" subtitle="مراسلات داخلية بين مستخدمي النظام بحسب أدوارهم (لا بريد خارجي)" /></div>
        <Card title="المحادثات"><Empty>محجوبة في المعاينة: الرسائل الخاصة لا يراها إلا أصحابها.</Empty></Card>
      </>
    );
  }
  const compose = sp.new === '1';

  const { data: list, error } = await supabase.rpc('list_conversations');
  if (error) throw new Error(error.message);
  const all = (list ?? []) as Conv[];
  const unreadCount = all.filter((c) => c.unread).length;
  const onlyUnread = sp.f === 'unread';
  const convs = onlyUnread ? all.filter((c) => c.unread) : all;

  let thread: Thread | null = null;
  if (!compose && sp.c && UUID_RE.test(sp.c)) {
    const r = await supabase.rpc('get_conversation', { p_conversation: sp.c });
    if (!r.error) thread = r.data as Thread;
  }

  return (
    <>
      <div className="mb-5">
        <ListHeader
          title="الرسائل"
          subtitle="مراسلات داخلية بين مستخدمي النظام بحسب أدوارهم (لا بريد خارجي)"
          action={<Link href="/correspondence?new=1" className={primaryLink}>رسالة جديدة</Link>}
        />
      </div>
      <div className="grid items-start gap-5 lg:grid-cols-[22rem_1fr]">
        <Card title={unreadCount ? `المحادثات · ${unreadCount} غير مقروءة` : 'المحادثات'}>
          {unreadCount ? (
            <div className="-mt-1 mb-3">
              <TabBar
                base="/correspondence"
                param="f"
                label="تصفية المحادثات"
                current={onlyUnread ? 'unread' : 'all'}
                tabs={[
                  ['all', `الكل (${all.length})`],
                  ['unread', `غير المقروءة (${unreadCount})`],
                ]}
              />
            </div>
          ) : null}
          {convs.length ? (
            <ul className="-mx-2 divide-y divide-line-soft">
              {convs.map((c) => (
                <li key={c.id}>
                  <Link href={`/correspondence?c=${c.id}`} className={`block rounded-xl px-2 py-3 transition hover:bg-navy-50/60 ${thread?.id === c.id ? 'bg-gold-50' : ''}`}>
                    <div className="flex items-center justify-between gap-2">
                      <span className={`truncate text-sm ${c.unread ? 'font-extrabold text-primary-container' : 'font-bold text-ink'}`}>{c.subject || c.participants.join('، ') || 'محادثة'}</span>
                      {c.unread ? <span className="flex h-5 min-w-5 items-center justify-center rounded-full bg-gold px-1.5 text-[11px] font-extrabold text-navy-900">{c.unread}</span> : null}
                    </div>
                    <div className="mt-0.5 truncate text-xs text-ink-muted">
                      {c.last_sender ? `${c.last_sender}: ` : ''}
                      {c.last_body}
                    </div>
                    <div className="mt-0.5 text-[11px] text-ink-muted">{when(c.last_message_at)}</div>
                  </Link>
                </li>
              ))}
            </ul>
          ) : (
            <Empty>لا محادثات بعد. ابدأ برسالة جديدة.</Empty>
          )}
        </Card>

        {compose ? (
          <Card title="رسالة جديدة">
            <ComposeForm />
          </Card>
        ) : thread ? (
          <Card title={thread.subject || 'محادثة'}>
            <div className="mb-4 flex flex-wrap items-center gap-1.5 border-b border-line pb-3 text-xs">
              <span className="font-bold text-gold-700">المشاركون :</span>
              {thread.participants.map((p) => (
                <span key={p.id} className="rounded-full bg-navy-50 px-2.5 py-1 font-bold text-navy">{p.id === me.profile.id ? 'أنت' : p.name}</span>
              ))}
            </div>
            <ul className="mb-4 space-y-3">
              {thread.messages.map((m) => {
                const mine = m.sender_id === me.profile.id;
                return (
                  <li key={m.id} className={`flex ${mine ? 'justify-start' : 'justify-end'}`}>
                    <div className={`max-w-[85%] rounded-2xl border px-4 py-2.5 ${mine ? 'border-gold/40 bg-gold-50' : 'border-line bg-navy-50/60'}`}>
                      <div className="mb-1 flex items-center justify-between gap-4 text-[11px] text-ink-muted">
                        <b className="text-primary-container">{mine ? 'أنت' : m.sender}</b>
                        <span>{when(m.created_at)}</span>
                      </div>
                      <p className="whitespace-pre-line text-sm leading-7">{m.body}</p>
                    </div>
                  </li>
                );
              })}
            </ul>
            <ReplyForm conversationId={thread.id} />
          </Card>
        ) : (
          <Card>
            <Empty>اختر محادثة من القائمة أو ابدأ رسالة جديدة.</Empty>
          </Card>
        )}
      </div>
    </>
  );
}
