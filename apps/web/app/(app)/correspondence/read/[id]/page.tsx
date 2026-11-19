// صفحة الاطلاع على كتاب أو تعميم أو محضر (spec/48، D131): للمستلم القراءة والإقرار، وللإدارة متابعة الاطلاع وكشف التوقيعات.
import { notFound } from 'next/navigation';
import { Badge, Card, PageHeader } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { Reader, type MyReceipt } from './Reader';
import { Receipts, type ReceiptRow } from './Receipts';

const KIND: Record<string, string> = { circular: 'تعميم', letter: 'كتاب', minutes: 'محضر اجتماع' };
const BASE = process.env.NEXT_PUBLIC_SITE_URL || 'https://app.sufaraaalquran.com';

export default async function ReadLetterPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase } = await requireSession();
  const { data: raw } = await supabase.rpc('get_letter', { p_id: id });
  const l = raw as { id: string; kind: string; title: string; subject: string | null; status: string; ref_number: string | null; access: 'manage' | 'view'; my_read_at: string | null } | null;
  if (!l || (l.status !== 'issued' && l.status !== 'cancelled')) notFound();
  const [{ data: mine }, { data: rec }] = await Promise.all([
    supabase.rpc('my_letter_receipt', { p_id: id }),
    l.access === 'manage' ? supabase.rpc('letter_receipts', { p_id: id }) : Promise.resolve({ data: null }),
  ]);
  const receipt = mine as MyReceipt | null;
  const rows = (rec as ReceiptRow[] | null) ?? null;
  const kind = KIND[l.kind] ?? 'كتاب';
  const back = l.kind === 'minutes' ? '/correspondence/minutes' : '/correspondence/circulars';
  const link = `${BASE}/correspondence/read/${id}`;
  const template =
    `السلام عليكم ورحمة الله {name}،\nصدر ${kind} رقم ${l.ref_number ?? ''} بعنوان «${l.title}»${l.subject ? ` ${l.subject}` : ''}.\nيُرجى الدخول إلى موقع الأكاديمية للاطلاع عليه والإقرار بالاطلاع:\n${link}`;

  return (
    <>
      <PageHeader title={`${kind}: ${l.title}`} subtitle={[l.ref_number, l.subject].filter(Boolean).join(' · ')} />
      {l.status === 'cancelled' ? <div className="mb-4"><Badge tone="red">هذا {kind} ملغى</Badge></div> : null}
      <div className="space-y-6">
        {rows ? (
          <Card title="متابعة الاطلاع">
            {rows.length ? <Receipts rows={rows} template={template} sheetHref={`/api/v1/letters/${id}/acks`} /> : <p className="text-sm text-ink-muted">لم يُرسل إلى أحد بعد. أرسله من صفحة {l.kind === 'minutes' ? 'المحاضر' : 'التعاميم والكتب'}.</p>}
          </Card>
        ) : null}
        <Reader id={id} receipt={receipt} isRecipient={!!receipt} canAck={l.status === 'issued'} pdfHref={`/api/v1/letters/${id}/pdf`} />
        <a href={back} className="inline-block text-sm font-bold text-navy underline">رجوع</a>
      </div>
    </>
  );
}
