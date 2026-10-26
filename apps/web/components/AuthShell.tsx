import type { ReactNode } from 'react';

// إطار صفحات الدخول والتحقق: خلفية كحلية بزخرفة، وبطاقة بقوس المحراب، والشعار
export function AuthShell({ title, subtitle, children }: { title: string; subtitle?: string; children: ReactNode }) {
  return (
    <main className="navy-surface relative flex min-h-screen items-center justify-center overflow-hidden px-4 py-10">
      <div className="pointer-events-none absolute -right-24 -top-24 h-80 w-80 rounded-full bg-gold/15 blur-3xl" aria-hidden="true" />
      <div className="pointer-events-none absolute -bottom-32 -left-16 h-96 w-96 rounded-full bg-navy-400/20 blur-3xl" aria-hidden="true" />
      <section className="relative w-full max-w-md rounded-[2rem] bg-white p-8 shadow-lift ring-1 ring-gold-300/40 sm:p-10">
        <div className="absolute inset-x-10 top-0 h-1 rounded-b-full bg-gold-gradient" aria-hidden="true" />
        <div className="mb-7 flex flex-col items-center text-center">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src="/logo.jpg" alt="شعار أكاديمية سفراء القرآن" width={112} height={112} className="mb-4 h-28 w-28 rounded-full object-contain ring-4 ring-gold-100" />
          <h1 className="font-display text-3xl font-bold text-navy">{title}</h1>
          {subtitle ? <p className="mt-1 text-sm font-semibold text-gold-600">{subtitle}</p> : null}
        </div>
        {children}
      </section>
    </main>
  );
}

export const inputClass =
  'w-full rounded-xl border border-navy-100 bg-white px-3.5 py-3 text-base text-slate-900 shadow-sm placeholder:text-slate-400 transition focus:border-gold focus:outline-none focus:ring-2 focus:ring-gold/30';
export const buttonClass =
  'w-full rounded-xl bg-navy px-4 py-3 text-base font-bold text-white shadow-md transition hover:bg-navy-700 hover:shadow-lg focus-visible:ring-2 focus-visible:ring-gold disabled:cursor-not-allowed disabled:opacity-60';
