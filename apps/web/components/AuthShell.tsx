import type { ReactNode } from 'react';
import { CornerOrnament, GoldDivider } from '@/components/Ornament';

// إطار صفحات الدخول والتحقق: خلفية كحلية بزخرفة، وبطاقة بقوس المحراب، والشعار.
// مضغوط ليظهر الدخول كاملاً بلا تمرير على شاشة حاسوب محمول وجوال؛ وdvh لا vh لأن شريط متصفح الجوال يقتطع من vh.
export function AuthShell({ title, subtitle, children }: { title: string; subtitle?: string; children: ReactNode }) {
  return (
    <main className="relative flex min-h-dvh items-center justify-center overflow-hidden bg-paper px-4 py-4">
      <CornerOrnament id="orn-auth" className="pointer-events-none absolute left-0 top-0 h-56 w-56 sm:h-80 sm:w-80" />
      <section className="relative w-full max-w-md rounded-[2rem] bg-white p-5 shadow-lift ring-1 ring-gold-300/40 sm:px-10 sm:py-6">
        <div className="absolute inset-x-10 top-0 h-1 rounded-b-full bg-gold-gradient" aria-hidden="true" />
        <div className="mb-4 flex flex-col items-center text-center">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src="/logo-224.webp" alt="شعار أكاديمية سفراء القرآن" width={80} height={80} className="mb-2 h-20 w-20 rounded-full object-contain ring-4 ring-gold-100" />
          <h1 className="font-display text-2xl font-extrabold text-navy">{title}</h1>
          {subtitle ? <p className="text-sm font-semibold text-gold-600">{subtitle}</p> : null}
        </div>
        {children}
        <GoldDivider className="mt-4 [@media(max-height:720px)]:hidden" />
      </section>
    </main>
  );
}

export const inputClass =
  'w-full rounded-xl border border-navy-100 bg-white px-3.5 py-3 text-base text-ink shadow-sm placeholder:text-ink-muted transition focus:border-gold focus:outline-none focus:ring-2 focus:ring-gold/30';
export const buttonClass =
  'w-full rounded-xl bg-navy px-4 py-3 text-base font-bold text-white shadow-md transition hover:bg-navy-700 hover:shadow-lg focus-visible:ring-2 focus-visible:ring-gold disabled:cursor-not-allowed disabled:opacity-60';
