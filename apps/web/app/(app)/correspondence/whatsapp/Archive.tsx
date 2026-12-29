'use client';
// أرشيف كل رسائل الواتساب: الآلية واليدوية. الأعداد أعلاه أزرار تصفية، والفاشلة تُعاد أو تُفتح في واتساب.
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { DataTable, FilterBar, Pager, cell, field } from '@/components/ListKit';
import { Badge, Empty, Notice, btnGhost } from '@/components/ui';
import { formatAt } from '@/lib/audit-filters';
import { describe, rpc } from '@/lib/client-api';
import { SOURCE_LABEL, STATUS_FILTER, outcomeText, statusOf, waLink, type ArchiveItem, type ArchivePage, type SendOutcome, type Source, type StatusFilter } from '@/lib/wa-messages';

const BASE = '/correspondence/whatsapp';

export function Archive({ data, days, status, source, q, page, pageSize }: { data: ArchivePage; days: number; status: StatusFilter | null; source: Source | null; q: string; page: number; pageSize: number }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [note, setNote] = useState<{ kind: 'success' | 'error' | 'info'; text: string } | null>(null);
  const href = (over: Record<string, string | number | null>) => {
    const p = new URLSearchParams();
    for (const [k, v] of Object.entries({ tab: 'archive', days, status, source, q, ...over })) if (v) p.set(k, String(v));
    return `${BASE}?${p.toString()}`;
  };
  const tiles: { key: StatusFilter | null; label: string; n: number; bad?: boolean }[] = [
    { key: null, label: 'كل الرسائل', n: data.counts.all },
    { key: 'sent', label: STATUS_FILTER.sent, n: data.counts.sent },
    { key: 'waiting', label: STATUS_FILTER.waiting, n: data.counts.waiting },
    { key: 'failed', label: STATUS_FILTER.failed, n: data.counts.failed, bad: true },
    { key: 'opened', label: STATUS_FILTER.opened, n: data.counts.opened },
  ];
  const failed = data.items.filter((m) => m.retry).map((m) => m.id);

  async function post(path: string, body: unknown) {
    setBusy(true); setNote(null);
    try {
      const res = await fetch(`/api/v1/whatsapp/${path}`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) });
      const json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
      if (res.ok) return json;
      setNote({ kind: 'error', text: typeof json.message_ar === 'string' ? json.message_ar : describe(String(json.code ?? 'internal'), json.details as Record<string, unknown> | undefined) });
    } catch {
      setNote({ kind: 'error', text: 'انقطع الاتصال، حاول مرة أخرى' });
    } finally {
      setBusy(false);
      router.refresh();
    }
    return null;
  }
  async function refresh() {
    const r = await post('refresh', {});
    if (r) setNote(Number(r.unreachable) ? { kind: 'info', text: 'تعذّر السؤال عن بعض الرسائل: خدمة الواتساب لا تستجيب الآن' } : { kind: 'success', text: 'حُدّثت الحالات' });
  }
  async function retry(ids: string[]) {
    const r = await post('retry', { ids });
    if (r) { const o = outcomeText(r as unknown as SendOutcome); setNote({ kind: o.ok ? 'success' : 'info', text: o.text }); }
  }
  async function opened(m: ArchiveItem) {
    const r = await rpc('wa_mark_opened', { p_id: m.id });
    if (!r.ok) setNote({ kind: 'error', text: r.message });
    router.refresh();
  }

  return (
    <div className="space-y-4">
      <div className="grid grid-cols-2 gap-2 sm:grid-cols-3 lg:grid-cols-5">
        {tiles.map((t) => (
          <Link key={t.label} href={href({ status: t.key })} aria-current={status === t.key ? 'true' : undefined}
            className={`rounded-2xl border-[1.5px] bg-white p-4 shadow-card transition hover:border-gold ${status === t.key ? 'border-gold' : 'border-line'}`}>
            <span className="block text-sm text-ink-muted">{t.label}</span>
            <span className={`mt-1 block text-2xl font-extrabold tabular-nums ${t.bad && t.n ? 'text-bad-fg' : 'text-navy'}`}>{t.n}</span>
          </Link>
        ))}
      </div>
      <FilterBar action={BASE} clearHref={q || source || status || days !== 30 ? `${BASE}?tab=archive` : undefined}>
        <input type="hidden" name="tab" value="archive" />
        <select name="days" defaultValue={String(days)} aria-label="الفترة" className={field}><option value="7">آخر 7 أيام</option><option value="30">آخر 30 يوماً</option><option value="366">آخر سنة</option></select>
        <select name="status" defaultValue={status ?? ''} aria-label="الحالة" className={field}><option value="">كل الحالات</option>{Object.entries(STATUS_FILTER).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
        <select name="source" defaultValue={source ?? ''} aria-label="النوع" className={field}><option value="">كل الأنواع</option>{Object.entries(SOURCE_LABEL).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
        <input name="q" defaultValue={q} placeholder="اسم المستلم أو عنوان الرسالة" aria-label="بحث" className={`${field} min-w-52 flex-1`} />
      </FilterBar>
      <div className="flex flex-wrap items-center gap-2">
        <button type="button" className={btnGhost} disabled={busy} onClick={() => void refresh()}>{busy ? 'لحظة…' : 'تحديث الحالات'}</button>
        {failed.length > 1 ? <button type="button" className={btnGhost} disabled={busy} onClick={() => void retry(failed)}>إعادة إرسال ما فشل في هذه الصفحة ({failed.length})</button> : null}
      </div>
      {note ? <Notice kind={note.kind}>{note.text}</Notice> : null}

      {data.items.length ? (
        <DataTable head={['الوقت', 'المستلم', 'الرسالة', 'الرقم', 'الحالة', 'أرسلها']} minWidth="56rem">
          {data.items.map((m) => {
            const s = statusOf(m.status);
            return (
              <tr key={`${m.source}-${m.id}`} className="align-top">
                <td className={`${cell} whitespace-nowrap tabular-nums`}><span dir="ltr">{formatAt(m.at)}</span></td>
                <td className={`${cell} font-bold text-navy`}>{m.name}</td>
                <td className={`${cell} max-w-sm`}>
                  {m.body ? <details><summary className="cursor-pointer font-bold text-navy">{m.title}</summary><p className="mt-2 whitespace-pre-line break-words rounded-xl bg-paper p-3 leading-7">{m.body}</p></details> : m.title}
                </td>
                <td className={`${cell} whitespace-nowrap tabular-nums`}>{m.phone ? <span dir="ltr">{m.phone}</span> : '—'}</td>
                <td className={cell}>
                  <Badge tone={s.tone}>{s.label}</Badge>
                  {m.error ? <p className="mt-1 text-xs leading-5 text-ink-muted">{m.error}</p> : null}
                  {m.retry ? (
                    <div className="mt-1.5 flex flex-wrap gap-3 text-xs font-bold text-gold-700">
                      <button type="button" className="hover:underline disabled:opacity-50" disabled={busy} onClick={() => void retry([m.id])}>إعادة الإرسال</button>
                      {m.phone && m.body && m.status !== 'nophone' ? <a href={waLink(m.phone, m.body)} target="_blank" rel="noopener noreferrer" className="hover:underline" onClick={() => void opened(m)}>فتح في واتساب</a> : null}
                    </div>
                  ) : null}
                </td>
                <td className={`${cell} text-ink-muted`}>{m.sender ?? 'آلي'}</td>
              </tr>
            );
          })}
        </DataTable>
      ) : <Empty>لا رسائل بهذه التصفية.</Empty>}
      <Pager page={page} pages={Math.ceil(data.total / pageSize)} total={data.total} from={(page - 1) * pageSize + 1} to={Math.min(page * pageSize, data.total)} href={(n) => href({ p: n })} />
    </div>
  );
}
