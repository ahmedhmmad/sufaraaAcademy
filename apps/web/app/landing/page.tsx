import type { Metadata } from 'next';
import { CornerOrnament, GoldDivider } from '@/components/Ornament';

export const metadata: Metadata = {
  title: { absolute: 'أكاديمية سفراء القرآن' },
  description: 'أكاديمية سفراء القرآن لتعليم القرآن الكريم وعلومه',
};

// تُقرأ عناوين البيئة وقت الطلب لا وقت البناء
export const dynamic = 'force-dynamic';

/**
 * صفحة الهبوط للنطاق الرئيسي (D99): غرضها الآن توجيه المستخدمين إلى تسجيل الدخول،
 * إلى أن تُغذّى بمحتوى تعريفي. الوسيط يعرضها على «/» في النطاق الرئيسي.
 */
export default function LandingPage() {
  const appUrl = (process.env.PUBLIC_APP_URL ?? '').replace(/\/+$/, '');
  const loginHref = `${appUrl}/login`;

  return (
    <main className="relative flex min-h-screen flex-col items-center justify-center overflow-hidden bg-paper px-4 py-12">
      <CornerOrnament id="orn-landing-a" className="pointer-events-none absolute left-0 top-0 h-56 w-56 sm:h-80 sm:w-80" />
      <CornerOrnament id="orn-landing-b" flip className="pointer-events-none absolute right-0 top-0 hidden h-80 w-80 lg:block" />

      <section className="relative w-full max-w-xl rounded-[2rem] bg-white p-8 text-center shadow-lift ring-1 ring-gold-300/40 sm:p-12">
        <div className="absolute inset-x-10 top-0 h-1 rounded-b-full bg-gold-gradient" aria-hidden="true" />
        {/* eslint-disable-next-line @next/next/no-img-element */}
        <img
          src="/logo-224.webp"
          alt="شعار أكاديمية سفراء القرآن"
          width={144}
          height={144}
          className="mx-auto mb-6 h-36 w-36 rounded-full object-contain ring-4 ring-gold-100"
        />
        <h1 className="font-display text-4xl font-extrabold text-navy sm:text-5xl">أكاديمية سفراء القرآن</h1>
        <p className="mt-3 text-lg font-semibold text-gold-700">لتعليم القرآن الكريم وعلومه</p>

        <GoldDivider className="my-8" />

        <p className="mx-auto max-w-md text-base leading-8 text-ink-muted">
          بوابة الأكاديمية للمحفّظين والمشرفين والإدارة: متابعة الحلقات والطلاب والتقارير.
        </p>

        <a
          href={loginHref}
          className="mt-8 inline-flex w-full items-center justify-center rounded-xl bg-gold-gradient px-6 py-4 text-lg font-bold text-navy shadow-md transition hover:shadow-lg focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-navy sm:w-auto sm:min-w-64"
        >
          تسجيل الدخول
        </a>
        <a href={`${appUrl}/elrean/catalog`} className="mt-5 block text-sm font-bold text-navy underline underline-offset-4">
          كتالوج دورات التعلّم
        </a>
      </section>

      <p className="relative mt-8 text-sm text-ink-muted" dir="ltr">
        SUFARAA AL-QURAN ACADEMY
      </p>
    </main>
  );
}
