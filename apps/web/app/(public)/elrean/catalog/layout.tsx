import Image from 'next/image';
import Link from 'next/link';
import type { ReactNode } from 'react';

export default function CatalogLayout({ children }: { children: ReactNode }) {
  return (
    <div className="min-h-screen bg-paper text-ink">
      <header className="border-b border-line bg-white">
        <div className="mx-auto flex max-w-6xl items-center justify-between gap-4 px-4 py-4 sm:px-8">
          <Link href="/elrean/catalog" className="flex items-center gap-3 font-extrabold text-navy">
            <Image src="/logo-96.webp" width={44} height={44} alt="" />
            <span>أكاديمية سفراء القرآن</span>
          </Link>
          <Link href="/login" className="text-sm font-bold text-navy underline underline-offset-4">تسجيل الدخول</Link>
        </div>
      </header>
      <main className="mx-auto max-w-6xl px-4 py-8 sm:px-8">{children}</main>
    </div>
  );
}
