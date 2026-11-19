'use client';

// متابعة الاطلاع للإدارة (spec/48، D131): حالة كل مستلم، وواتساب برسالة جاهزة يضغط المرسل «إرسال»، وكشف توقيعات الاطلاع.
// والإرسال الآلي عبر SendWhats (D133) حين يكون مفعّلاً: تذكير لمن لم يُقرّ دفعة واحدة، وحالة رسالة كل مستلم؛ والزر اليدوي احتياط.
import { useRouter } from 'next/navigation';
import { useEffect, useState } from 'react';
import { Badge, Notice, btnGhost, btnPrimary } from '@/components/ui';
import { letterWhatsapp, refreshLetterWhatsapp } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { withHonorific } from '@/lib/honorific';

export interface ReceiptRow {
  user_id: string; name: string; honorific: string | null; title: string | null; phone: string | null; sent_at: string;
  opened_at: string | null; view_seconds: number; reached_end: boolean; pages: number | null; read_complete_at: string | null; acknowledged_at: string | null;
  wa_status?: string | null; wa_sent_at?: string | null; wa_delivered_at?: string | null; wa_error?: string | null; wa_count?: number; wa_sent_by?: string | null;
}

const WA: Record<string, { label: string; tone: 'green' | 'navy' | 'gold' | 'gray' | 'red' }> = {
  pending: { label: 'جارٍ الإرسال', tone: 'gray' }, queued: { label: 'في الطابور', tone: 'gray' }, sending: { label: 'جارٍ الإرسال', tone: 'gray' },
  sent: { label: 'أُرسلت', tone: 'gold' }, delivered: { label: 'وصلت', tone: 'navy' }, read: { label: 'قُرئت', tone: 'green' },
  failed: { label: 'فشلت', tone: 'red' }, rejected: { label: 'رقم غير صالح', tone: 'red' }, cancelled: { label: 'أُلغيت', tone: 'red' },
};
const IN_FLIGHT = ['pending', 'queued', 'sending', 'sent'];

function state(r: ReceiptRow): { label: string; tone: 'green' | 'navy' | 'gold' | 'gray' } {
  if (r.acknowledged_at) return { label: 'أقرّ بالاطلاع', tone: 'green' };
  if (r.read_complete_at) return { label: 'قرأه', tone: 'navy' };
  if (r.opened_at) return { label: 'فتحه', tone: 'gold' };
  return { label: 'لم يفتحه', tone: 'gray' };
}
const mins = (s: number) => (s < 60 ? `${s} ث` : `${Math.round(s / 60)} د`);
const digits = (p: string | null) => (p ?? '').replace(/[^\d]/g, '').replace(/^00/, '');

export function waLink(phone: string | null, text: string): string | null {
  const d = digits(phone);
  return d.length >= 8 ? `https://wa.me/${d}?text=${encodeURIComponent(text)}` : null;
}

/** template فيه {name} يُستبدل باسم المستلم */
export function Receipts({ letterId, rows, template, sheetHref, waAuto }: { letterId: string; rows: ReceiptRow[]; template: string; sheetHref: string; waAuto: boolean }) {
  const message = (name: string) => template.replace('{name}', name);
  const router = useRouter();
  const { busy, error, done, ready, run } = useAction();
  const inFlight = rows.some((r) => r.wa_status && IN_FLIGHT.includes(r.wa_status));
  // حالات الرسائل التي في الطريق تُحدَّث من SendWhats عند الفتح، ثم كل 20 ثانية ما دامت في الطريق
  useEffect(() => {
    if (!waAuto || !inFlight) return;
    let stop = false;
    const tick = async () => { if (!stop && (await refreshLetterWhatsapp(letterId)) > 0) router.refresh(); };
    void tick();
    const t = setInterval(() => void tick(), 20_000);
    return () => { stop = true; clearInterval(t); };
  }, [waAuto, inFlight, letterId, router]);
  const pendingAuto = rows.filter((r) => !r.acknowledged_at && waLink(r.phone, '')).length;
  const [queue, setQueue] = useState<number | null>(null);
  const late = rows.filter((r) => !r.acknowledged_at && waLink(r.phone, ''));
  const counts = { ack: rows.filter((r) => r.acknowledged_at).length, read: rows.filter((r) => r.read_complete_at).length, open: rows.filter((r) => r.opened_at).length };
  const next = queue !== null ? late[queue] : null;
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-2 text-sm">
        <Badge tone="gray">المستلمون {rows.length}</Badge>
        <Badge tone="gold">فتحوه {counts.open}</Badge>
        <Badge tone="navy">قرؤوه {counts.read}</Badge>
        <Badge tone="green">أقرّوا {counts.ack}</Badge>
        <a className={`${btnPrimary} ms-auto`} href={sheetHref} target="_blank" rel="noreferrer">كشف توقيعات الاطلاع PDF</a>
      </div>
      {waAuto && pendingAuto ? (
        <div className="flex flex-wrap items-center gap-2 rounded-xl border border-gold bg-gold-soft p-3 text-sm">
          <button type="button" className={btnPrimary} disabled={busy || !ready}
            onClick={() => void run(() => letterWhatsapp(letterId, 'pending'), { success: 'أُرسل التذكير إلى طابور الواتساب' }).then((d) => { if (d === null) router.refresh(); })}>
            {busy ? 'جارٍ الإرسال…' : `تذكير بواتساب لمن لم يُقرّ (${pendingAuto})`}
          </button>
          <span className="text-xs text-ink-muted">يُرسل آلياً من رقم الأكاديمية؛ ومن أُرسل له خلال 10 دقائق لا يُعاد له.</span>
          {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
        </div>
      ) : null}
      {late.length ? (
        <div className="flex flex-wrap items-center gap-2 rounded-xl border border-line bg-navy-50 p-3 text-sm">
          {next ? (
            <>
              <span className="font-bold text-navy">{(queue ?? 0) + 1} من {late.length}: {withHonorific(next.name, next.honorific)}</span>
              <a className={btnPrimary} href={waLink(next.phone, message(withHonorific(next.name, next.honorific)))!} target="_blank" rel="noreferrer"
                onClick={() => setTimeout(() => setQueue((q) => (q !== null && q + 1 < late.length ? q + 1 : null)), 300)}>
                فتح واتساب
              </a>
              <button type="button" className={btnGhost} onClick={() => setQueue(null)}>إيقاف</button>
            </>
          ) : (
            <button type="button" className={btnGhost} onClick={() => setQueue(0)}>واتساب لمن لم يُقرّ بعد ({late.length}) واحداً واحداً</button>
          )}
        </div>
      ) : null}
      <div className="overflow-x-auto rounded-2xl border border-line bg-white shadow-card">
        <table className="w-full min-w-[52rem] text-sm">
          <thead className="bg-gold text-navy">
            <tr>{['م', 'الاسم', 'الحالة', 'أول فتح', 'مدة القراءة', 'أقرّ', 'واتساب', ''].map((h) => <th key={h} className="border border-navy px-3 py-2 text-start text-xs font-extrabold">{h}</th>)}</tr>
          </thead>
          <tbody>
            {rows.map((r, i) => {
              const s = state(r);
              const wa = waLink(r.phone, message(withHonorific(r.name, r.honorific)));
              return (
                <tr key={r.user_id} className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
                  <td className="border border-navy px-3 py-2 tabular-nums">{i + 1}</td>
                  <td className="border border-navy px-3 py-2"><b className="text-navy">{withHonorific(r.name, r.honorific)}</b>{r.title ? <span className="block text-xs text-ink-muted">{r.title}</span> : null}</td>
                  <td className="border border-navy px-3 py-2"><Badge tone={s.tone}>{s.label}</Badge>{r.opened_at && !r.read_complete_at && r.reached_end ? <span className="block text-xs text-ink-muted">وصل إلى آخره</span> : null}</td>
                  <td className="border border-navy px-3 py-2 tabular-nums">{r.opened_at ? new Date(r.opened_at).toLocaleString('ar-EG', { dateStyle: 'short', timeStyle: 'short' }) : '—'}</td>
                  <td className="border border-navy px-3 py-2 tabular-nums">{r.view_seconds ? mins(r.view_seconds) : '—'}</td>
                  <td className="border border-navy px-3 py-2 tabular-nums">{r.acknowledged_at ? new Date(r.acknowledged_at).toLocaleString('ar-EG', { dateStyle: 'short', timeStyle: 'short' }) : '—'}</td>
                  <td className="border border-navy px-3 py-2">
                    {r.wa_status && WA[r.wa_status] ? (
                      <span title={[r.wa_sent_by ? `أرسلها ${r.wa_sent_by}` : '', r.wa_count && r.wa_count > 1 ? `${r.wa_count} مرات` : ''].filter(Boolean).join(' · ')}>
                        <Badge tone={WA[r.wa_status]!.tone}>{WA[r.wa_status]!.label}</Badge>
                        {r.wa_sent_at ? <span className="block text-xs tabular-nums text-ink-muted">{new Date(r.wa_sent_at).toLocaleString('ar-EG', { dateStyle: 'short', timeStyle: 'short' })}</span> : null}
                        {r.wa_error && ['failed', 'rejected', 'cancelled'].includes(r.wa_status) ? <span className="block max-w-48 text-xs text-ink-muted">{r.wa_error}</span> : null}
                      </span>
                    ) : '—'}
                  </td>
                  <td className="border border-navy px-3 py-2">{wa && !r.acknowledged_at ? <a className={btnGhost} href={wa} target="_blank" rel="noreferrer">واتساب</a> : !wa ? <span className="text-xs text-ink-muted">لا رقم</span> : null}</td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
      <p className="text-xs text-ink-muted">«قرأه»: بقي على الكتاب مدة كافية لحجمه (20 ثانية لكل صفحة) ووصل إلى آخره. «واتساب» يفتح المحادثة برسالة جاهزة، وترسلها أنت{waAuto ? '؛ وهو احتياط إن فشلت الرسالة الآلية لرقم' : ''}.</p>
    </div>
  );
}
