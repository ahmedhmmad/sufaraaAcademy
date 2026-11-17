import type { Metadata } from 'next';
import { getAcademyContacts, LETTERHEAD_SRC, LetterheadFooter } from '@/components/LetterheadFooter';
import { notFound } from 'next/navigation';
import type { Donation } from '@/app/(app)/finance/Donations';
import { PrintToolbar } from '@/app/report-print/[circle]/PrintToolbar';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';

export const metadata: Metadata = { title: 'إيصال تبرع' };

// إيصال التبرع على ورق الأكاديمية الرسمي (9-4)
export default async function DonationPrint({ params }: { params: Promise<{ id: string }> }) {
  const contacts = await getAcademyContacts();
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase } = await requireSession();
  const { data } = await supabase.rpc('list_donations');
  const d = ((data ?? []) as Donation[]).find((x) => x.id === id);
  if (!d) notFound();
  const rows: [string, string][] = [
    ['رقم الإيصال', d.receipt_no],
    ['التاريخ', d.date],
    ['المتبرع', d.donor ?? '—'],
    ['نوع التبرع', d.kind === 'cash' ? 'نقدي' : 'عيني'],
    d.kind === 'cash' ? ['المبلغ', `${d.amount} ${d.currency}`] : ['الوصف', d.description ?? '—'],
    ...(d.estimated_value ? ([['القيمة التقديرية', `${d.estimated_value} ${d.currency}`]] as [string, string][]) : []),
    ['الغرض', d.purpose ?? '—'],
  ];
  return (
    <div className="report-print bg-navy-100 print:bg-white">
      <style>{`
        @page { size: A4; margin: 0; }
        @media print { html, body { background: #fff !important; margin: 0; } }
        .report-print * { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
        .page { position: relative; width: 210mm; height: 297mm; overflow: hidden; background: #fff; }
        @media screen { .page { margin: 16px auto; box-shadow: 0 6px 24px rgba(15,35,82,.18); } }
        .page > .lh { position: absolute; inset: 0; width: 100%; height: 100%; }
        .page > .safe { position: absolute; top: 70mm; bottom: 31mm; right: 15mm; left: 15mm; }
      `}</style>
      <PrintToolbar auto={false} fileName={`إيصال ${d.receipt_no}`} />
      <section className="page">
        {/* eslint-disable-next-line @next/next/no-img-element */}
        <img src={LETTERHEAD_SRC} alt="" className="lh" />
            <LetterheadFooter contacts={contacts} />
        <div className="safe text-ink">
          <h1 className="mb-6 text-center text-xl font-extrabold text-navy">إيصال تبرع</h1>
          <div className="space-y-2 text-sm font-bold">
            {rows.map(([k, v]) => (
              <p key={k}>
                <span className="text-gold-700">{k} : </span>
                <span className="text-navy">{v}</span>
              </p>
            ))}
          </div>
          <p className="mt-8 text-center text-sm font-bold text-navy">تقبّل الله منكم وجزاكم خيراً</p>
        </div>
      </section>
    </div>
  );
}
