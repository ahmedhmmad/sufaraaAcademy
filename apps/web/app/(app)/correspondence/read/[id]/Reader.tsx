'use client';

// صفحة الاطلاع (spec/48، D131): الكتاب في إطار بارتفاعه الكامل، وتُرسل نبضة كل 5 ثوانٍ والصفحة ظاهرة (المدة، والوصول إلى الآخر،
// وعدد الصفحات)، فيُعرف أنه فتحه وقرأه ولو لم يضغط شيئاً؛ ثم «أقرّ بالاطلاع».
import { useRouter } from 'next/navigation';
import { useEffect, useRef, useState } from 'react';
import { Badge, btnGhost, btnPrimary, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';

export interface MyReceipt { opened_at: string | null; read_complete_at: string | null; acknowledged_at: string | null; view_seconds: number }
const A4_PX = 1123; // 297mm بدقة 96

export function Reader({ id, receipt, isRecipient, canAck, pdfHref }: { id: string; receipt: MyReceipt | null; isRecipient: boolean; canAck: boolean; pdfHref: string }) {
  const router = useRouter();
  const frame = useRef<HTMLIFrameElement>(null);
  const [height, setHeight] = useState(1200);
  const [r, setR] = useState<MyReceipt | null>(receipt);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const reachedEnd = useRef(false);
  const pages = useRef(1);

  // ارتفاع الإطار = ارتفاع الكتاب، فيُقرأ بتمرير الصفحة نفسها
  function fit() {
    const doc = frame.current?.contentDocument;
    if (!doc) return;
    const h = Math.max(doc.documentElement.scrollHeight, doc.body?.scrollHeight ?? 0);
    setHeight(h + 8);
    pages.current = Math.max(1, Math.round(h / A4_PX));
  }

  useEffect(() => {
    if (!isRecipient) return;
    const onScroll = () => {
      const el = frame.current;
      if (!el) return;
      const bottom = el.getBoundingClientRect().bottom;
      if (bottom <= window.innerHeight + 40) reachedEnd.current = true;
    };
    window.addEventListener('scroll', onScroll, { passive: true });
    onScroll();
    // نبضة كل 5 ثوانٍ والصفحة ظاهرة في المقدمة
    const t = setInterval(async () => {
      if (document.visibilityState !== 'visible' || !document.hasFocus()) return;
      onScroll();
      const res = await rpc<MyReceipt | null>('letter_view_ping', { p_id: id, p_seconds: 5, p_reached_end: reachedEnd.current, p_pages: pages.current });
      if (res.ok && res.data) setR((x) => ({ ...(x ?? { opened_at: null, acknowledged_at: null, read_complete_at: null, view_seconds: 0 }), ...res.data! }));
    }, 5000);
    // أول فتح فوراً
    void rpc('letter_view_ping', { p_id: id, p_seconds: 0, p_reached_end: false, p_pages: null });
    return () => { clearInterval(t); window.removeEventListener('scroll', onScroll); };
  }, [id, isRecipient]);

  async function ack() {
    if (!window.confirm('أقرّ بأني اطّلعت على هذا الكتاب. يُحفظ إقراري بتوقيعي ووقته، ولا يُلغى.')) return;
    setBusy(true); setErr(null);
    const res = await rpc<{ acknowledged_at: string }>('acknowledge_letter', { p_id: id });
    setBusy(false);
    if (!res.ok) return setErr(res.message);
    setR((x) => ({ ...(x as MyReceipt), acknowledged_at: res.data.acknowledged_at }));
    router.refresh();
  }

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        {isRecipient ? (
          r?.acknowledged_at ? <Badge tone="green">أقررتَ بالاطلاع {r.acknowledged_at.slice(0, 10)}</Badge>
          : r?.read_complete_at ? <Badge tone="navy">قرأتَه</Badge>
          : <Badge tone="gold">اقرأ الكتاب إلى آخره ثم أقرّ بالاطلاع</Badge>
        ) : null}
        <a className={`${btnGhost} ms-auto`} href={pdfHref} target="_blank" rel="noreferrer">تنزيل PDF</a>
      </div>
      <div className="overflow-hidden rounded-2xl border border-line bg-white shadow-card">
        <iframe ref={frame} src={`/api/v1/letters/${id}/view`} title="نص الكتاب" onLoad={fit} style={{ height }} className="block w-full border-0" scrolling="no" />
      </div>
      {isRecipient && canAck && !r?.acknowledged_at ? (
        <div className="space-y-2 rounded-2xl border border-gold bg-gold-soft p-4">
          <p className="text-sm text-navy">بعد قراءتك الكتاب أقرّ بالاطلاع عليه؛ يُرسل إقرارك إلى الإدارة بتوقيعك في «كشف الاطلاع».</p>
          <button type="button" className={btnPrimary} disabled={busy} onClick={() => void ack()}>{busy ? 'جارٍ الحفظ…' : 'أقرّ بأني اطّلعت على هذا الكتاب'}</button>
          {err ? <Notice kind="error">{err}</Notice> : null}
        </div>
      ) : null}
    </div>
  );
}
