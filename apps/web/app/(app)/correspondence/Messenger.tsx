'use client';

import { useRouter } from 'next/navigation';
import { useEffect, useRef, useState } from 'react';
import { btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

interface Recipient {
  id: string;
  name: string;
  hint: string;
}

/** الرد داخل محادثة قائمة */
export function ReplyForm({ conversationId }: { conversationId: string }) {
  const { busy, error, ready, run } = useAction();
  const [body, setBody] = useState('');
  return (
    <form
      className="space-y-2 border-t border-line-soft pt-3"
      onSubmit={async (e) => {
        e.preventDefault();
        if (!body.trim()) return;
        await run(() => rpc('send_message', { p_conversation: conversationId, p_body: body }), { onOk: () => setBody('') });
      }}
    >
      <label htmlFor="reply-body" className="sr-only">
        رسالتك
      </label>
      <textarea id="reply-body" value={body} onChange={(e) => setBody(e.target.value)} rows={3} maxLength={5000} placeholder="اكتب ردّك…" className={`${inputCls} h-auto w-full resize-y py-2`} />
      <div className="flex items-center gap-3">
        <button type="submit" className={btnPrimary} disabled={busy || !ready || !body.trim()}>
          {busy ? 'جارٍ الإرسال…' : 'إرسال'}
        </button>
        {error ? <Notice kind="error">{error}</Notice> : null}
      </div>
    </form>
  );
}

/** رسالة جديدة: بحث عن المستلمين المسموحين (يحدّدهم الخادم بحسب دورك) ثم الموضوع والنص */
export function ComposeForm() {
  const router = useRouter();
  const { busy, error, ready, run } = useAction();
  const [q, setQ] = useState('');
  const [results, setResults] = useState<Recipient[]>([]);
  const [chosen, setChosen] = useState<Recipient[]>([]);
  const [subject, setSubject] = useState('');
  const [body, setBody] = useState('');
  const seq = useRef(0);

  useEffect(() => {
    const mine = ++seq.current;
    const t = setTimeout(async () => {
      const r = await rpc<Recipient[]>('list_message_recipients', { p_q: q, p_limit: 20 });
      if (mine === seq.current && r.ok) setResults(r.data);
    }, 200);
    return () => clearTimeout(t);
  }, [q]);

  const add = (r: Recipient) => setChosen((c) => (c.some((x) => x.id === r.id) ? c : [...c, r]));
  return (
    <form
      className="space-y-4"
      onSubmit={async (e) => {
        e.preventDefault();
        await run(() => rpc<{ id: string }>('start_conversation', { p_recipients: chosen.map((c) => c.id), p_subject: subject, p_body: body }), {
          refresh: false,
          onOk: (c) => router.push(`/correspondence?c=${c.id}`),
        });
      }}
    >
      <Field label="إلى" htmlFor="msg-to" hint="يظهر هنا من يحق لك مراسلته فقط">
        <div className="space-y-2">
          {chosen.length ? (
            <div className="flex flex-wrap gap-1.5">
              {chosen.map((c) => (
                <button key={c.id} type="button" onClick={() => setChosen((x) => x.filter((y) => y.id !== c.id))} className="inline-flex items-center gap-1.5 rounded-full border border-gold bg-gold-50 px-3 py-1 text-xs font-bold text-primary-container" aria-label={`إزالة ${c.name}`}>
                  {c.name} <span aria-hidden="true">×</span>
                </button>
              ))}
            </div>
          ) : null}
          <input id="msg-to" value={q} onChange={(e) => setQ(e.target.value)} placeholder="ابحث باسم المستلم…" className={`${inputCls} w-full`} autoComplete="off" />
          <ul className="max-h-56 divide-y divide-line-soft overflow-y-auto rounded-xl border border-line bg-white">
            {results.length ? (
              results.map((r) => (
                <li key={r.id}>
                  <button type="button" onClick={() => add(r)} disabled={chosen.some((c) => c.id === r.id)} className="flex w-full items-center justify-between gap-3 px-3 py-2 text-start text-sm hover:bg-navy-50 disabled:opacity-40">
                    <span className="font-bold text-primary-container">{r.name}</span>
                    <span className="truncate text-xs text-ink-muted">{r.hint}</span>
                  </button>
                </li>
              ))
            ) : (
              <li className="px-3 py-5 text-center text-sm text-ink-muted">لا نتائج.</li>
            )}
          </ul>
        </div>
      </Field>
      <Field label="الموضوع (اختياري)" htmlFor="msg-subject">
        <input id="msg-subject" value={subject} onChange={(e) => setSubject(e.target.value)} maxLength={200} className={`${inputCls} w-full`} />
      </Field>
      <Field label="الرسالة" htmlFor="msg-body">
        <textarea id="msg-body" value={body} onChange={(e) => setBody(e.target.value)} rows={6} maxLength={5000} required className={`${inputCls} h-auto w-full resize-y py-2`} />
      </Field>
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" className={btnPrimary} disabled={busy || !ready || !chosen.length || !body.trim()}>
          {busy ? 'جارٍ الإرسال…' : `إرسال إلى ${chosen.length || ''}`.trim()}
        </button>
        <button type="button" className={btnGhost} onClick={() => router.push('/correspondence')}>
          إلغاء
        </button>
        {error ? <Notice kind="error">{error}</Notice> : null}
      </div>
    </form>
  );
}
