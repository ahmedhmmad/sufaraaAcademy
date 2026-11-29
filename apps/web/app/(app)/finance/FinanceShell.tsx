'use client';

import Link from 'next/link';
import { useState, type ReactNode } from 'react';
import { AcademyIcon } from '@/components/AcademyIcon';
import { SignOutButton } from '@/components/SignOutButton';
import { useHydrated } from '@/components/useHydrated';

export function FinanceShell({ name, role, title, navigation, roleSwitcher, notifications, studentSearch, children }: {
  name: string; role: string; title: string; navigation: ReactNode; roleSwitcher?: ReactNode;
  notifications: number; studentSearch: boolean; children: ReactNode;
}) {
  const [menu, setMenu] = useState(false);
  const ready = useHydrated();

  return (
    <div dir="rtl" className="finance-workspace min-h-screen bg-paper" onKeyDown={(event) => {
      if (event.key === 'Escape') setMenu(false);
    }}>
      {menu ? <button type="button" aria-label="إغلاق القائمة" className="finance-scrim" onClick={() => setMenu(false)} /> : null}
      <aside id="finance-sidebar" className="finance-sidebar" data-open={menu} onClick={(event) => {
        if (event.target instanceof Element && event.target.closest('a')) setMenu(false);
      }}>
        <Link href="/" className="finance-brand">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src="/logo-96.webp" alt="" width={43} height={43} />
          <span><strong>سفراء القرآن</strong><small>نظام إدارة الأكاديمية</small></span>
        </Link>
        <button type="button" onClick={() => setMenu(false)} aria-label="إغلاق القائمة" className="finance-mobile-close"><AcademyIcon name="close" size={18} /></button>
        {navigation}
        <div className="mt-auto pt-5">
          <Link href="/" className="finance-sidebar-link"><AcademyIcon name="home" size={17} />العودة إلى نظام الأكاديمية</Link>
          <div className="finance-user">
            <span aria-hidden="true">{name.trim()[0]}</span>
            <div className="min-w-0 flex-1"><strong className="block truncate" title={name}>{name}</strong><small>{role}</small></div>
            <SignOutButton className="rounded-md px-1.5 py-1 text-xs text-white hover:bg-white/10" />
          </div>
        </div>
      </aside>
      <div className="finance-main">
        <header className="finance-topbar">
          <div className="flex min-w-0 items-center gap-2">
            <button type="button" aria-label="فتح القائمة" aria-expanded={menu} aria-controls="finance-sidebar"
              disabled={!ready} onClick={() => setMenu(!menu)} className="finance-icon-button finance-mobile-menu"><AcademyIcon name="menu" size={19} /></button>
            <span className="finance-crumb">المالية</span>
            <span className="finance-crumb" aria-hidden="true">‹</span>
            <strong className="truncate text-navy">{title}</strong>
          </div>
          <div className="flex shrink-0 items-center gap-2">
            {roleSwitcher ?? <span className="finance-role"><small>الصلاحية</small>{role}</span>}
            {studentSearch ? <Link href="/students" className="finance-icon-button finance-search" aria-label="البحث عن طالب"><AcademyIcon name="search" size={18} /></Link> : null}
            <Link href="/notifications" className="finance-icon-button relative" aria-label="الإشعارات">
              <svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8"><path d="M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9m-8 12a2 2 0 0 0 4 0" /></svg>
              {notifications > 0 ? <span className="absolute end-1 top-1 h-1.5 w-1.5 rounded-full bg-gold" /> : null}
            </Link>
          </div>
        </header>
        <main className="finance-page">{children}</main>
      </div>
    </div>
  );
}
