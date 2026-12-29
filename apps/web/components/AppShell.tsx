'use client';

import Link from 'next/link';
import { LinkPending } from './LinkPending';
import { usePathname, useRouter } from 'next/navigation';
import { memo, useCallback, useEffect, useLayoutEffect, useRef, useState, type FormEvent, type ReactNode } from 'react';
import { Icon } from '@/components/icons';
import { BackButton } from '@/components/BackButton';
import { CornerOrnament, GoldDivider } from '@/components/Ornament';
import { SignOutButton } from '@/components/SignOutButton';
import { shortName } from '@/lib/honorific';
import { screenOfPath } from '@/lib/screens';

export type IconName = 'home' | 'today' | 'structure' | 'students' | 'staff' | 'exams' | 'import' | 'book' | 'chart' | 'shield' | 'mail' | 'clipboard' | 'star' | 'bell' | 'alert';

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
  match: string[];
  tabs: SectionTab[];
}
export interface QuickAction {
  href: string;
  label: string;
}

const isActive = (pathname: string, prefixes: string[]) =>
  prefixes.some((p) => (p === '/' ? pathname === '/' : pathname === p || pathname.startsWith(`${p}/`)));

function Brand() {
  return (
    <Link href="/" className="flex items-center gap-3">
      {/* eslint-disable-next-line @next/next/no-img-element */}
      <img src="/logo-96.webp" alt="" width={48} height={48} decoding="async" className="h-12 w-12 shrink-0 rounded-xl object-contain ring-2 ring-gold-300/70" />
      <span className="min-w-0 leading-tight">
        <span className="block text-xl font-extrabold text-white">سفراء القرآن</span>
        <span className="block text-[11px] font-bold text-gold-300">إدارة الحلقات والعلوم الشرعية</span>
      </span>
    </Link>
  );
}

/** أطول بادئة مطابقة تحدد العنصر النشط وحده (الأرشيف داخل /correspondence لا يُبرز «المراسلات» معه) */
function activeHref(groups: NavGroup[], pathname: string): string | null {
  let best: { href: string; len: number } | null = null;
  for (const it of groups.flatMap((g) => g.items)) {
    for (const m of it.match) {
      if (isActive(pathname, [m]) && (!best || m.length > best.len)) best = { href: it.href, len: m.length };
    }
  }
  return best?.href ?? null;
}

const NavList = memo(function NavList({ groups, current, home, onNavigate, prefetch }: { groups: NavGroup[]; current: string | null; home: boolean; prefetch?: boolean; onNavigate?: () => void }) {

  return (
    <nav aria-label="التنقل الرئيسي" className="space-y-6">
      {groups.map((g, gi) => (
        <div key={gi}>
          {g.title ? <div className="ui-navgroup mb-2 px-3 text-xs font-bold text-gold-300">{g.title}</div> : null}
          <ul className="space-y-1">
            {g.items.map((it) => {
              const active = it.href === current;
              return (
                <li key={it.href}>
                  <Link
                    href={it.href}
                    prefetch={prefetch ?? (it.href === '/' ? true : undefined)}
                    onClick={onNavigate}
                    aria-current={active ? 'page' : undefined}
                    className={`ui-navitem group relative flex items-center gap-3 rounded-xl px-3 py-2.5 text-[15px] font-bold transition ${
                      active ? 'bg-gold-gradient text-navy-900 shadow-md' : 'text-white/90 hover:bg-white/10 hover:text-white'
                    }`}
                  >
                    <span className={active ? 'text-navy-900' : 'text-gold-300 group-hover:text-gold-200'}>{Icon[it.icon]()}</span>
                    {it.label}
                    {it.href === '/students' && home ? <LinkPending /> : null}
                  </Link>
                </li>
              );
            })}
          </ul>
        </div>
      ))}
    </nav>
  );
});

function UserCard({ name, roles }: { name: string; roles: string }) {
  return (
    <div className="rounded-2xl bg-white/10 p-3 ring-1 ring-white/10">
      <div className="flex items-center gap-3">
        <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-gold-gradient text-lg font-extrabold text-navy-900" aria-hidden="true">
          {name.trim().charAt(0)}
        </span>
        <div className="min-w-0 leading-tight">
          <div className="truncate text-sm font-bold text-white" title={name}>{shortName(name)}</div>
          <div className="truncate text-[11px] text-white/70">{roles}</div>
        </div>
      </div>
      <SignOutButton className="mt-3 flex w-full items-center justify-center gap-2 rounded-xl border border-white/30 px-3 py-2 text-sm font-bold text-white transition hover:bg-white/10" />
    </div>
  );
}

const DesktopSidebar = memo(function DesktopSidebar({ groups, current, home, prefetch, name, roles }: {
  groups: NavGroup[];
  current: string | null;
  home: boolean;
  prefetch?: boolean;
  name: string;
  roles: string;
}) {
  return (
  <aside className="hidden w-[280px] shrink-0 bg-side shadow-lift lg:block" aria-label="القائمة">
    <div className="sticky top-0 flex h-screen flex-col gap-6 overflow-y-auto p-5">
      <Brand />
      <GoldDivider />
      <div className="flex-1">
        <NavList prefetch={prefetch} groups={groups} current={current} home={home} />
      </div>
      <UserCard name={name} roles={roles} />
    </div>
  </aside>
  );
});

/** الشريط العلوي: المركز الحالي، والتاريخ (ميلادي | هجري)، و«عرض ك» لمدير النظام، وقائمة الإجراء السريع وفيها بحث الطلاب */
const TopBar = memo(function TopBar({ centerLabel, dateLine, quick, onMenu, crumb, name, notifications, studentSearch, roleSwitcher, viewAs, prefetch }: { prefetch?: boolean; roleSwitcher: ReactNode; viewAs: ReactNode; centerLabel: string; dateLine: string; quick: QuickAction[]; onMenu: () => void; crumb: string; name: string; notifications: number; studentSearch: boolean }) {
  const router = useRouter();
  const [q, setQ] = useState('');
  const [open, setOpen] = useState(false);
  const menuRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!open) return;
    const close = (e: MouseEvent) => {
      if (!menuRef.current?.contains(e.target as Node)) setOpen(false);
    };
    document.addEventListener('mousedown', close);
    return () => document.removeEventListener('mousedown', close);
  }, [open]);

  function onSearch(e: FormEvent) {
    e.preventDefault();
    const term = q.trim();
    setOpen(false);
    router.push(term ? `/students?q=${encodeURIComponent(term)}` : '/students');
  }

  return (
    <header className="ui-topbar sticky top-0 z-30 flex h-16 items-center gap-3 border-b border-line/70 bg-white/85 px-4 backdrop-blur-md sm:px-6">
      <button type="button" onClick={onMenu} aria-label="فتح القائمة" className="rounded-xl p-2 text-primary-container hover:bg-navy-50 lg:hidden">
        {Icon.menu('h-6 w-6')}
      </button>
      {roleSwitcher}
      <span className="ui-crumbs hidden items-center gap-2 text-sm text-ink-muted">
        <span>أكاديمية سفراء القرآن</span>
        <span aria-hidden="true">‹</span>
        <b className="text-ink">{crumb}</b>
      </span>
      <span className="hidden items-center gap-2 rounded-xl bg-navy-50 px-3 py-2 text-sm font-bold text-primary-container md:inline-flex">
        {Icon.structure('h-4 w-4 text-gold-600')} {centerLabel}
      </span>
      <span className="hidden items-center gap-2 rounded-xl border border-line bg-white px-3 py-2 text-xs font-bold text-ink-muted xl:inline-flex">
        {Icon.today('h-4 w-4 text-gold-600')} {dateLine}
      </span>
      {viewAs ?? <div className="min-w-0 flex-1" />}
      {quick.length || studentSearch ? (
        <div className="relative" ref={menuRef}>
          <button
            type="button"
            onClick={() => setOpen((v) => !v)}
            aria-expanded={open}
            aria-haspopup="true"
            className="inline-flex h-10 items-center gap-2 rounded-xl bg-brand px-4 text-sm font-bold text-white shadow-sm transition hover:bg-brand-hover"
          >
            {Icon.plus('h-4 w-4')} <span className="hidden sm:inline">إجراء سريع</span>
          </button>
          {open ? (
            <div className="absolute end-0 top-12 z-40 w-72 max-w-[calc(100vw-2rem)] rounded-2xl border border-gold/20 bg-white p-1.5 shadow-lift">
              {studentSearch ? (
                <form onSubmit={onSearch} role="search" className="relative p-1.5">
                  <input
                    value={q}
                    onChange={(e) => setQ(e.target.value)}
                    autoFocus
                    placeholder="بحث عن طالب بالاسم…"
                    aria-label="بحث عن طالب"
                    className="h-10 w-full rounded-xl border-[1.5px] border-line bg-white ps-4 pe-10 text-sm text-ink placeholder:text-ink-muted focus:border-gold focus:outline-none focus:ring-[3px] focus:ring-gold/20"
                  />
                  <button type="submit" aria-label="بحث" className="absolute end-3 top-1/2 -translate-y-1/2 rounded-lg p-1.5 text-ink-muted hover:text-primary-container">
                    {Icon.search('h-4 w-4')}
                  </button>
                </form>
              ) : null}
            <ul>
              {quick.map((a) => (
                <li key={a.href + a.label}>
                  <Link href={a.href} onClick={() => setOpen(false)} className="block rounded-xl px-3 py-2.5 text-sm font-bold text-primary-container hover:bg-navy-50">
                    {a.label}
                  </Link>
                </li>
              ))}
            </ul>
            </div>
          ) : null}
        </div>
      ) : null}
      <Link
        href="/notifications"
        prefetch={prefetch}
        aria-label={notifications ? `الإشعارات: ${notifications} غير مقروء` : 'الإشعارات'}
        className="relative inline-flex h-10 w-10 shrink-0 items-center justify-center rounded-xl border border-line bg-white text-navy hover:bg-navy-50"
      >
        {Icon.bell('h-5 w-5')}
        {notifications ? (
          <span className="absolute -end-1 -top-1 min-w-5 rounded-full bg-gold px-1 text-center text-[11px] font-extrabold leading-5 text-navy-900 tabular-nums">
            {notifications > 99 ? '99+' : notifications}
          </span>
        ) : null}
      </Link>
      <AvatarMenu name={name} />
    </header>
  );
});

/** الأفاتار بجانب الجرس: قائمة بأمان الحساب (ومعه «توقيعي») وتسجيل الخروج */
function AvatarMenu({ name }: { name: string }) {
  const [open, setOpen] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
  const pathname = usePathname();
  useEffect(() => setOpen(false), [pathname]);
  useEffect(() => {
    if (!open) return;
    const close = (e: MouseEvent) => { if (ref.current && !ref.current.contains(e.target as Node)) setOpen(false); };
    const esc = (e: KeyboardEvent) => { if (e.key === 'Escape') setOpen(false); };
    document.addEventListener('mousedown', close);
    document.addEventListener('keydown', esc);
    return () => { document.removeEventListener('mousedown', close); document.removeEventListener('keydown', esc); };
  }, [open]);
  return (
    <div className="ui-topavatar relative hidden shrink-0" ref={ref}>
      <button
        type="button"
        onClick={() => setOpen((v) => !v)}
        aria-expanded={open}
        aria-haspopup="menu"
        aria-label="قائمة الحساب"
        className="flex h-10 w-10 items-center justify-center rounded-full bg-gold-gradient text-sm font-extrabold text-navy-900 hover:ring-[3px] hover:ring-gold/30"
      >
        {name.trim().charAt(0)}
      </button>
      {open ? (
        <div role="menu" className="absolute end-0 top-12 z-40 w-56 rounded-2xl border border-gold/20 bg-white p-1.5 shadow-lift">
          <p className="truncate px-3 py-2 text-xs font-bold text-ink-muted">{name}</p>
          <Link href="/security" role="menuitem" onClick={() => setOpen(false)} className="block rounded-xl px-3 py-2.5 text-sm font-bold text-primary-container hover:bg-navy-50">
            أمان الحساب
          </Link>
          <SignOutButton className="block w-full rounded-xl px-3 py-2.5 text-start text-sm font-bold text-bad-fg hover:bg-navy-50" />
        </div>
      ) : null}
    </div>
  );
}

export function AppShell({
  groups,
  sections,
  name,
  roles,
  centerLabel,
  dateLine,
  quick,
  notifications = 0,
  studentSearch = true,
  hiddenScreens = [],
  teacherOnly = false,
  roleSwitcher = null,
  viewAs = null,
  viewing = false,
  children,
}: {
  groups: NavGroup[];
  sections: Section[];
  name: string;
  roles: string;
  centerLabel: string;
  dateLine: string;
  quick: QuickAction[];
  notifications?: number;
  /** D159: شريط البحث عن طالب يُخفى عمّن أُخفيت عنه شاشة الطلاب */
  studentSearch?: boolean;
  /** D160: الشاشات المخفية عن المستخدم (من «الصلاحيات»): لا تُعرض ولو فُتح رابطها مباشرة */
  hiddenScreens?: string[];
  teacherOnly?: boolean;
  /** مبدِّل الدور لمن له أكثر من دور (D167) */
  roleSwitcher?: ReactNode;
  /** «عرض ك» (spec/118): خانة مدير النظام، أو شريط المعاينة أثناءها */
  viewAs?: ReactNode;
  viewing?: boolean;
  children: ReactNode;
}) {
  const pathname = usePathname();
  // The teacher dashboard already prepares the roster; leave other destinations on demand.
  const prioritizeTabs = pathname === '/programs' || pathname === '/reports/monthly' || pathname === '/reports/export';
  // Let the initial dashboard frame render before the sidebar starts fetching routes.
  const [initialHomeFramePending, setInitialHomeFramePending] = useState(pathname === '/');
  useEffect(() => {
    if (!initialHomeFramePending) return;
    let frame = requestAnimationFrame(() => {
      frame = requestAnimationFrame(() => setInitialHomeFramePending(false));
    });
    return () => cancelAnimationFrame(frame);
  }, [initialHomeFramePending]);
  const prefetch = (initialHomeFramePending && pathname === '/') || prioritizeTabs || teacherOnly && (pathname === '/' || pathname === '/students') ? false : undefined;
  const [open, setOpen] = useState(false);
  useEffect(() => setOpen(false), [pathname]);

  const current = activeHref(groups, pathname);
  const openMenu = useCallback(() => setOpen(true), []);
  const section = sections.find((s) => isActive(pathname, s.match));
  const crumb = groups.flatMap((g) => g.items).find((it) => isActive(pathname, it.match))?.label ?? '';
  const tabs = section && section.tabs.length > 1 ? section.tabs : null;
  const activeTab = tabs?.filter(t => isActive(pathname, [t.href])).sort((a, b) => b.href.length - a.href.length)[0];
  // D301: صفحة «الإعدادات» نفسها تحرس أقسامها (أدوات النظام تبقى لمن أُخفيت عنه الإعدادات)
  const hidden = pathname !== '/settings' && hiddenScreens.includes(screenOfPath(pathname) ?? '');
  const router = useRouter();
  const warmCenters = pathname === '/programs' && tabs?.some(tab => tab.href === '/centers');
  const warmExport = pathname === '/reports/monthly' && tabs?.some(tab => tab.href === '/reports/export');
  useEffect(() => {
    if (warmCenters) void import('@/app/(app)/centers/CenterCreateDetails').catch(() => {});

  }, [warmCenters]);
  useLayoutEffect(() => {
    if (!warmExport) return;
    router.prefetch('/reports/export');
    void import('@/app/(app)/reports/export/ExportTable').catch(() => {});
  }, [router, warmExport]);

  // شاشة المالية لها إطارها وقائمتها الثابتة: شريط المعاينة عائم أسفلها
  if (pathname === '/finance' && !hidden) return <>{viewing ? <div className="fixed bottom-4 end-4 z-50 flex w-[26rem] max-w-[calc(100vw-2rem)] rounded-xl shadow-lift">{viewAs}</div> : null}{children}</>;

  return (
    <div className="min-h-screen lg:flex" data-report-table-view={pathname === '/reports/monthly' || pathname === '/reports/export' ? true : undefined}>
      {/* الشريط الجانبي (280px) */}
      <DesktopSidebar groups={groups} current={current} home={pathname === '/'} prefetch={prefetch} name={name} roles={roles} />

      <div className="relative min-w-0 flex-1">
        <CornerOrnament id="orn-app" className="ui-ornament pointer-events-none absolute left-0 top-16 z-0 h-44 w-44 opacity-95 max-sm:h-28 max-sm:w-28" />
        <TopBar prefetch={prefetch} centerLabel={centerLabel} dateLine={dateLine} quick={quick} onMenu={openMenu} crumb={crumb} name={name} notifications={notifications} studentSearch={studentSearch} roleSwitcher={roleSwitcher} viewAs={viewAs} />

        {open ? (
          <div className="fixed inset-0 z-50 lg:hidden" role="dialog" aria-modal="true" aria-label="القائمة">
            <button type="button" aria-label="إغلاق القائمة" className="absolute inset-0 bg-navy-900/65 backdrop-blur-sm" onClick={() => setOpen(false)} />
            <div className="absolute inset-y-0 start-0 flex w-[280px] max-w-[88vw] flex-col gap-5 overflow-y-auto bg-side p-5 shadow-lift">
              <div className="flex items-center justify-between">
                <Brand />
                <button type="button" onClick={() => setOpen(false)} aria-label="إغلاق" className="rounded-xl p-2 text-white hover:bg-white/10">
                  {Icon.close('h-5 w-5')}
                </button>
              </div>
              <div className="flex-1">
                <NavList prefetch={prefetch} groups={groups} current={current} home={pathname === '/'} onNavigate={() => setOpen(false)} />
              </div>
              <UserCard name={name} roles={roles} />
            </div>
          </div>
        ) : null}

        <main className="relative z-10 mx-auto max-w-[1536px] px-4 py-6 sm:px-8 lg:py-8">
          {tabs ? (
            <div className="ui-tabs mb-6 flex gap-1 overflow-x-auto rounded-2xl border border-line bg-white p-1.5 shadow-card" role="tablist" aria-label="أقسام">
              {tabs.map((t) => {

                const active = activeTab?.href === t.href;
                return (
                  <Link
                    key={t.href}
                    href={t.href}
                    scroll={t.href === '/reports/export' ? false : undefined}
                    onNavigate={warmExport && t.href === '/reports/export' ? (event) => {
                      // This destination is already prefetched and has no pending-link indicator.
                      event.preventDefault();
                      router.push(t.href, { scroll: false });
                    } : undefined}
                    prefetch={
                      (!active && (t.href === '/centers' || (!warmExport && t.href === '/reports/export'))) ||
                      (t.href === '/sections/hifz' && pathname === '/centers') || (prioritizeTabs ? false : undefined)
                    }
                    role="tab"
                    aria-selected={active}
                    className={`ui-tab whitespace-nowrap rounded-xl px-5 py-2.5 text-sm font-bold transition ${active ? 'bg-gold-50 text-primary-container shadow-card ring-1 ring-gold/60' : 'text-ink-muted hover:bg-navy-50 hover:text-primary-container'}`}
                  >
                    {t.label}
                  </Link>
                );
              })}
            </div>
          ) : null}
          {hidden ? (
            <div role="alert" className="mx-auto max-w-xl rounded-2xl border border-line bg-white p-8 text-center shadow-card">
              <p className="text-lg font-extrabold text-navy">هذه الشاشة غير متاحة لحسابك</p>
              <p className="mt-2 text-sm text-ink-muted">أخفتها إدارة الأكاديمية من «الصلاحيات». للاستفسار راجع مدير النظام.</p>
              <Link href="/" className="mt-4 inline-block text-sm font-bold text-gold-700 underline">الرئيسية</Link>
            </div>
          ) : <><BackButton />{children}</>}
        </main>
      </div>
    </div>
  );
}
