import type { ReactNode } from 'react';

// إطار صفحات الدخول والتحقق: الشعار وبطاقة وسطية بهوية الأكاديمية
export function AuthShell({ title, subtitle, children }: { title: string; subtitle?: string; children: ReactNode }) {
  return (
    <main className="flex min-h-screen items-center justify-center bg-navy px-4 py-10">
      <section className="w-full max-w-md rounded-2xl bg-white p-8 shadow-xl">
        <div className="mb-6 flex flex-col items-center text-center">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src="/logo.jpg" alt="شعار أكاديمية سفراء القرآن" width={96} height={96} className="mb-4 h-24 w-24 rounded-xl object-contain" />
          <h1 className="text-2xl font-bold text-navy">{title}</h1>
          {subtitle ? <p className="mt-1 text-sm text-slate-600">{subtitle}</p> : null}
        </div>
        {children}
      </section>
    </main>
  );
}

export const inputClass =
  'w-full rounded-lg border border-slate-300 bg-white px-3 py-2.5 text-base text-slate-900 placeholder:text-slate-400 focus:border-gold';
export const buttonClass =
  'w-full rounded-lg bg-navy px-4 py-3 text-base font-medium text-white transition hover:bg-navy-700 disabled:cursor-not-allowed disabled:opacity-60';
