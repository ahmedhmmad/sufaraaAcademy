import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { PrintToolbar } from '@/app/report-print/[circle]/PrintToolbar';
import { getAcademyContacts, LETTERHEAD_SRC, LetterheadFooter } from '@/components/LetterheadFooter';
import { can, screenHidden } from '@/lib/me';
import { COLLECTION_METHODS, FINANCE_STATUS, financeAmount, type FinanceData } from '@/lib/finance-workflows';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';

export const metadata: Metadata = { title: 'سند الصرف' };

export default async function FinanceVoucherPrint({ params, searchParams }: {
  params: Promise<{ id: string }>; searchParams: Promise<{ center?: string }>;
}) {
  const [{ id }, { center }] = await Promise.all([params, searchParams]);
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();
  if (!can(me, 'finance.read') || screenHidden(me, 'finance')) notFound();

  // Use the same scoped read as the voucher list, including its payroll permissions.
  const { data, error } = await supabase.rpc('finance_workflows', {
    p_tab: center === 'academy' ? 'academy-expenses' : 'expenses',
    p_center: center && UUID_RE.test(center) ? center : null,
  });
  const voucher = (data as FinanceData | null)?.vouchers.find((item) => item.id === id);
  if (error || !voucher) notFound();

  const title = `سند الصرف رقم ${voucher.number}`;
  const contacts = await getAcademyContacts();
  const facts = [
    ['الجهة', voucher.center],
    ['الحالة', FINANCE_STATUS[voucher.status] ?? voucher.status],
    ['تاريخ إعداد السند', voucher.created_at.slice(0, 10)],
    ['أعدّه', voucher.creator],
    ['اعتمده', voucher.approver],
    ['تاريخ الصرف', voucher.paid_on],
    ['نفّذ الصرف', voucher.payer],
    ['مصدر الصرف', voucher.paid_on ? (voucher.funded_by_academy ? 'خزينة الأكاديمية' : 'خزينة المركز') : null],
    ['طريقة الصرف', voucher.methods?.map((method) => COLLECTION_METHODS[method]).join('، ')],
    ['الطلبية المرتبطة', voucher.request_number],
  ] as const;

  return (
    <div dir="rtl" className="bg-navy-50 print:bg-white">
      <style>{`
        @page { size: A4; margin: 0; }
        @media print { html, body { margin: 0; } }
        .voucher-print { position: relative; width: 210mm; height: 297mm; print-color-adjust: exact; }
        @media screen { .voucher-print { margin: 16px auto; box-shadow: 0 6px 24px rgba(15,35,82,.18); } }
      `}</style>
      <PrintToolbar auto={false} fileName={title} />
      <article className="voucher-print bg-white">
        {/* eslint-disable-next-line @next/next/no-img-element */}
        <img className="absolute inset-0 h-full w-full" src={LETTERHEAD_SRC} alt="" />
        <LetterheadFooter contacts={contacts} />
        <div className="absolute inset-x-[15mm] top-[70mm] text-sm text-ink">
          <h1 className="mb-4 text-center text-xl font-extrabold text-navy">{title}</h1>
          <dl className="mb-4 grid grid-cols-2 gap-x-5 gap-y-2">
            {facts.filter(([, value]) => Boolean(value)).map(([label, value]) => (
              <div key={label} className="min-w-0 border-b border-line py-1">
                <dt className="text-xs font-bold text-gold-700">{label}</dt>
                <dd className="break-words text-navy"><bdi>{value}</bdi></dd>
              </div>
            ))}
            <div className="col-span-2 min-w-0 border-b border-line py-1">
              <dt className="text-xs font-bold text-gold-700">البيان</dt>
              <dd className="whitespace-pre-wrap break-words text-navy"><bdi>{voucher.title}</bdi></dd>
            </div>
          </dl>
          <table className="w-full border-collapse text-center">
            <thead><tr className="bg-gold font-bold text-navy">
              <th className="border border-navy p-2">العملة</th><th className="border border-navy p-2">المبلغ</th>
            </tr></thead>
            <tbody>{Object.entries(voucher.amounts).map(([currency, amount]) => (
              <tr key={currency} className="bg-white">
                <td className="border border-navy p-2">{currency}</td>
                <td className="border border-navy p-2" dir="ltr">{financeAmount(String(amount))}</td>
              </tr>
            ))}</tbody>
          </table>
        </div>
      </article>
    </div>
  );
}
