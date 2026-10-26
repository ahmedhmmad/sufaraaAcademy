'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { useEffect, useState, type ReactNode } from 'react';
import { Icon } from '@/components/icons';
import { SignOutButton } from '@/components/SignOutButton';

export type IconName = 'home' | 'today' | 'structure' | 'students' | 'staff' | 'exams' | 'import' | 'book' | 'chart';

export interface NavEntry {
  href: string;
  label: string;
  icon: IconName;
  /** مسارات تُفعِّل هذا العنصر (القسم المدمج كله) */
  match: string[];
}
export interface NavGroup {
  title?: string;
  items: NavEntry[];
}
export interface SectionTab {
  href: string;
  label: string;
}
export interface Section {
  /** المسارات التي ينتمي إليها القسم */
  match: string[];
  tabs: SectionTab[];
}

const isActive = (pathname: string, prefixes: string[]) =>
  prefixes.some((p) => (p === '/' ? pathname === '/' : pathname === p || pathname.startsWith(`${p}/`)));

function Brand({ compact = false }: { compact?: boolean }) {
  return (
    <Link href="/" className="flex items-center gap-3">
      {/* eslint-disable-next-line @next/next/no-img-element */}
      <img src="/logo.jpg" alt="" width={compact ? 40 : 52} height={compact ? 40 : 52} className={`${compact ? 'h-10 w-10' : 'h-[52px] w-[52px]'} shrink-0 rounded-full bg-white object-contain p-0.5 ring-2 ring-gold-300`} />
      <span className="min-w-0 leading-tight">
        <span className="block font-display text-xl font-bold text-white">أكاديمية سفراء القرآن</span>
        {!compact ? <span className="block text-[11px] text-gold-300">لتعليم القرآن الكريم وعلومه</span> : null}
      </span>
    </Link>
  );
}

function NavList({ groups, pathname, onNavigate }: { groups: NavGroup[]; pathname: string; onNavigate?: () => void }) {
  return (
    <nav aria-label="التنقل الرئيسي" className="space-y-5">
      {groups.map((g, gi) => (
        <div key={gi}>
          {g.title ? <div className="mb-1.5 px-3 text-[11px] font-bold uppercase tracking-wide text-gold-300/80">{g.title}</div> : null}
          <ul className="space-y-0.5">
            {g.items.map((it) => {
              const active = isActive(pathname, it.match);
              return (
                <li key={it.href}>
                  <Link
                    href={it.href}
                    onClick={onNavigate}
                    aria-current={active ? 'page' : undefined}
                    className={`group flex items-center gap-3 rounded-xl px-3 py-2.5 text-sm font-semibold transition ${
                      active ? 'bg-gold-gradient text-navy-900 shadow-md' : 'text-white/85 hover:bg-white/10 hover:text-white'
                    }`}
                  >
                    <span className={active ? 'text-navy-900' : 'text-gold-300 group-hover:text-gold-200'}>{Icon[it.icon]()}</span>
                    {it.label}
                  </Link>
                </li>
              );
            })}
          </ul>
        </div>
      ))}
    </nav>
  );
}

function UserCard({ name, roles }: { name: string; roles: string }) {
  return (
    <div className="rounded-2xl bg-white/10 p-3 ring-1 ring-white/10">
      <div className="flex items-center gap-3">
        <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-gold-gradient font-display text-lg font-bold text-navy-900" aria-hidden="true">
          {name.trim().charAt(0)}
        </span>
        <div className="min-w-0 leading-tight">
          <div className="truncate text-sm font-bold text-white">{name}</div>
          <div className="truncate text-[11px] text-white/65">{roles}</div>
        </div>
      </div>
      <SignOutButton className="mt-3 flex w-full items-center justify-center gap-2 rounded-xl border border-white/25 px-3 py-2 text-sm font-semibold text-white transition hover:bg-white/10" />
    </div>
  );
}

export function AppShell({ groups, sections, name, roles, children }: { groups: NavGroup[]; sections: Section[]; name: string; roles: string; children: ReactNode }) {
  const pathname = usePathname();
  const [open, setOpen] = useState(false);
  useEffect(() => setOpen(false), [pathname]);

  const section = sections.find((s) => isActive(pathname, s.match));
  const tabs = section && section.tabs.length > 1 ? section.tabs : null;

  return (
    <div className="min-h-screen lg:flex">
      {/* الشريط الجانبي (سطح المكتب) */}
      <aside className="navy-surface hidden w-72 shrink-0 lg:block" aria-label="القائمة">
        <div className="sticky top-0 flex h-screen flex-col gap-6 overflow-y-auto p-5">
          <Brand />
          <div className="h-px bg-gradient-to-l from-transparent via-gold-300/50 to-transparent" aria-hidden="true" />
          <div className="flex-1">
            <NavList groups={groups} pathname={pathname} />
          </div>
          <UserCard name={name} roles={roles} />
        </div>
      </aside>

      <div className="min-w-0 flex-1">
        {/* شريط الجوال */}
        <header className="navy-surface sticky top-0 z-30 flex items-center justify-between px-4 py-3 lg:hidden">
          <Brand compact />
          <button type="button" onClick={() => setOpen(true)} aria-label="فتح القائمة" aria-expanded={open} className="rounded-xl p-2 text-white hover:bg-white/10">
            {Icon.menu('h-6 w-6')}
          </button>
        </header>
        {open ? (
          <div className="fixed inset-0 z-40 lg:hidden" role="dialog" aria-modal="true" aria-label="القائمة">
            <button type="button" aria-label="إغلاق القائمة" className="absolute inset-0 bg-navy-900/60" onClick={() => setOpen(false)} />
            <div className="navy-surface absolute inset-y-0 start-0 flex w-72 max-w-[85vw] flex-col gap-5 overflow-y-auto p-5 shadow-lift">
              <div className="flex items-center justify-between">
                <Brand compact />
                <button type="button" onClick={() => setOpen(false)} aria-label="إغلاق" className="rounded-xl p-2 text-white hover:bg-white/10">
                  {Icon.close('h-5 w-5')}
                </button>
              </div>
              <div className="flex-1">
                <NavList groups={groups} pathname={pathname} onNavigate={() => setOpen(false)} />
              </div>
              <UserCard name={name} roles={roles} />
            </div>
          </div>
        ) : null}

        <main className="mx-auto max-w-6xl px-4 py-6 sm:px-6 lg:py-8">
          {tabs ? (
            <div className="mb-6 flex gap-1 overflow-x-auto rounded-2xl border border-navy-100/70 bg-white p-1.5 shadow-card" role="tablist" aria-label="أقسام">
              {tabs.map((t) => {
                const active = isActive(pathname, [t.href]);
                return (
                  <Link
                    key={t.href}
                    href={t.href}
                    role="tab"
                    aria-selected={active}
                    className={`whitespace-nowrap rounded-xl px-4 py-2 text-sm font-bold transition ${active ? 'bg-navy text-white shadow' : 'text-navy-600 hover:bg-gold-50'}`}
                  >
                    {t.label}
                  </Link>
                );
              })}
            </div>
          ) : null}
          {children}
        </main>
      </div>
    </div>
  );
}
