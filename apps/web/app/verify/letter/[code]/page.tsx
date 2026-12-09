import type { Metadata } from 'next';
import { signerDisplay } from '@/lib/honorific';
import { verifyLetter } from '@/lib/server/verify-letter';
import { FileCheck } from '../../[code]/FileCheck';

export const metadata: Metadata = { title: 'التحقق من كتاب', robots: { index: false } };
export const dynamic = 'force-dynamic';

/** صفحة التحقق العامة من كتاب أو تعميم (D124): صحيح أو ملغى، والختم، ومطابقة الملف في المتصفح */
export default async function VerifyLetterPage({ params }: { params: Promise<{ code: string }> }) {
  const { code } = await params;
  const r = await verifyLetter(code);
  const ok = r && r.status === 'issued' && r.seal_valid;
  const kind = ({ circular: 'التعميم', warning: 'التنبيه', attention: 'لفت النظر' } as Record<string, string>)[r?.kind ?? ''] ?? 'الكتاب';
  return (
    <main dir="rtl" className="min-h-screen bg-paper px-4 py-10 text-ink">
      <div className="mx-auto max-w-xl space-y-5">
        <div className="text-center">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src="/logo-96.webp" alt="" width={72} height={72} className="mx-auto" />
          <h1 className="mt-2 text-2xl font-extrabold text-navy">التحقق من كتاب رسمي</h1>
          <p className="text-sm text-ink-muted">أكاديمية سفراء القرآن</p>
        </div>
        {!r ? (
          <section className="rounded-2xl border-2 border-bad-bd bg-bad-bg p-5 text-center font-bold text-bad-fg">لا يوجد كتاب بهذا الرمز.</section>
        ) : (
          <section className={`rounded-2xl border-2 p-5 ${ok ? 'border-gold bg-white' : 'border-bad-bd bg-bad-bg'}`}>
            <p className={`mb-4 text-center text-xl font-extrabold ${ok ? 'text-ok-fg' : 'text-bad-fg'}`}>
              {r.status === 'cancelled' ? `✕ ${kind} ملغى` : r.seal_valid ? `✓ ${kind} صحيح صادر عن الأكاديمية` : '✕ الختم غير صالح'}
            </p>
            <dl className="grid grid-cols-[auto_1fr] gap-x-4 gap-y-2 text-sm">
              <dt className="text-gold-700">الرقم</dt>
              <dd className="font-bold text-navy" dir="ltr">{r.ref_number}</dd>
              <dt className="text-gold-700">العنوان</dt>
              <dd className="font-bold text-navy">{r.title}{r.subject ? ` — ${r.subject}` : ''}</dd>
              <dt className="text-gold-700">التاريخ</dt>
              <dd className="font-bold text-navy">{r.issued_on.split('-').reverse().join('/')}م{r.hijri_date ? ` الموافق ${r.hijri_date}` : ''}</dd>
              <dt className="text-gold-700">الموقّعون</dt>
              <dd className="font-bold text-navy">{r.signers.map((s) => `${s.title}: ${signerDisplay(s.name, s.honorific)}${s.signed ? ' (موقَّع)' : ''}`).join('، ')}</dd>
              {r.status === 'cancelled' ? (
                <>
                  <dt className="text-gold-700">سبب الإلغاء</dt>
                  <dd className="font-bold text-bad-fg">{r.cancel_reason}</dd>
                </>
              ) : null}
            </dl>
          </section>
        )}
        {r ? <FileCheck sha256={r.pdf_sha256} what={kind} /> : null}
      </div>
    </main>
  );
}
