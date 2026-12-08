import type { Metadata } from 'next';
import { verifyCertificate } from '@/lib/server/verify-certificate';
import { FileCheck } from './FileCheck';

export const metadata: Metadata = { title: 'التحقق من شهادة', robots: { index: false } };
export const dynamic = 'force-dynamic';

const KIND_AR: Record<string, string> = { course_completion: 'إتمام دورة', khatm: 'ختم القرآن الكريم', juz_pass: 'اجتياز جزء', honor: 'تكريم', ijazah: 'إجازة' };

/** صفحة التحقق العامة (بلا دخول، BR-6.4): صحيحة أو ملغاة مع السبب، والختم، ومطابقة الملف في المتصفح (لا يُرفع الملف) */
export default async function VerifyPage({ params }: { params: Promise<{ code: string }> }) {
  const { code } = await params;
  const r = await verifyCertificate(code);
  const ok = r && r.status === 'issued' && r.seal_valid;
  return (
    <main dir="rtl" className="min-h-screen bg-paper px-4 py-10 text-ink">
      <div className="mx-auto max-w-xl space-y-5">
        <div className="text-center">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src="/logo-96.webp" alt="" width={72} height={72} className="mx-auto" />
          <h1 className="mt-2 text-2xl font-extrabold text-navy">التحقق من شهادة</h1>
          <p className="text-sm text-ink-muted">أكاديمية سفراء القرآن</p>
        </div>
        {!r ? (
          <section className="rounded-2xl border-2 border-bad-bd bg-bad-bg p-5 text-center font-bold text-bad-fg">لا توجد شهادة بهذا الرمز.</section>
        ) : (
          <section className={`rounded-2xl border-2 p-5 ${ok ? 'border-gold bg-white' : 'border-bad-bd bg-bad-bg'}`}>
            <p className={`mb-4 text-center text-xl font-extrabold ${ok ? 'text-ok-fg' : 'text-bad-fg'}`}>
              {r.status === 'revoked' ? '✕ شهادة ملغاة' : r.seal_valid ? '✓ شهادة صحيحة صادرة عن الأكاديمية' : '✕ الختم غير صالح'}
            </p>
            <dl className="grid grid-cols-[auto_1fr] gap-x-4 gap-y-2 text-sm">
              <dt className="text-gold-700">الرقم</dt>
              <dd className="font-bold text-navy" dir="ltr">{r.serial}</dd>
              <dt className="text-gold-700">الشهادة</dt>
              <dd className="font-bold text-navy">{r.title} ({KIND_AR[r.kind] ?? r.kind})</dd>
              <dt className="text-gold-700">صاحبها</dt>
              <dd className="font-bold text-navy">{r.name_hidden ? 'مخفي بطلب صاحبه (طابق الملف أدناه)' : r.student}</dd>
              {r.related ? (
                <>
                  <dt className="text-gold-700">عن</dt>
                  <dd className="font-bold text-navy">{r.related}</dd>
                </>
              ) : null}
              <dt className="text-gold-700">المركز</dt>
              <dd className="font-bold text-navy">{r.center}</dd>
              <dt className="text-gold-700">تاريخ الإصدار</dt>
              <dd className="font-bold text-navy">{new Date(r.issued_at).toLocaleDateString('ar-EG')}</dd>
              {r.status === 'revoked' ? (
                <>
                  <dt className="text-gold-700">سبب الإلغاء</dt>
                  <dd className="font-bold text-bad-fg">{r.revoke_reason}</dd>
                </>
              ) : null}
            </dl>
            {r.replaced_by ? (
              <p className="mt-4 text-sm">
                صدرت بديلتها:{' '}
                <a href={`/verify/${r.replaced_by.code}`} className="font-bold text-navy underline" dir="ltr">
                  {r.replaced_by.serial}
                </a>
              </p>
            ) : null}
          </section>
        )}
        {r ? <FileCheck sha256={r.pdf_sha256} previous={r.previous} /> : null}
      </div>
    </main>
  );
}
