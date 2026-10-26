import type { ReactNode } from 'react';
import { NavLinks, type NavItem } from '@/components/NavLinks';
import { SignOutButton } from '@/components/SignOutButton';
import { ROLE_LABELS_AR } from '@/lib/gate';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';

export default async function AppLayout({ children }: { children: ReactNode }) {
  const { me } = await requireSession();

  // القائمة للعرض فقط؛ كل صفحة ودالة تفحص الصلاحية في قاعدة البيانات بنفسها
  const items: NavItem[] = [{ href: '/', label: 'الرئيسية' }];
  if (me.memberships.some((m) => m.role === 'teacher')) items.push({ href: '/today', label: 'يومي' });
  if (can(me, 'centers.read')) items.push({ href: '/centers', label: 'المراكز' });
  if (can(me, 'circles.read')) items.push({ href: '/circles', label: 'الحلقات' });
  if (can(me, 'students.read')) items.push({ href: '/students', label: 'الطلاب' });
  if (can(me, 'staff.read')) items.push({ href: '/staff', label: 'الطاقم' });
  items.push({ href: '/exams', label: 'الاختبارات' });
  if (can(me, 'evaluation_templates.manage') || can(me, 'exams.create')) items.push({ href: '/evaluation-templates', label: 'قوالب التقييم' });
  if (can(me, 'teacher_attendance.read')) items.push({ href: '/attendance', label: 'حضور المعلمين' });
  if (can(me, 'users.create_student') || can(me, 'users.create_staff') || can(me, 'work.record_past_day') || can(me, 'teacher_attendance.correct')) items.push({ href: '/import', label: 'استيراد Excel' });

  const roles = [...new Set([...me.global_roles, ...me.memberships.map((m) => m.role)])].map((r) => ROLE_LABELS_AR[r] ?? r);

  return (
    <div className="min-h-screen">
      <header className="bg-navy text-white">
        <div className="mx-auto flex max-w-6xl items-center justify-between gap-3 px-4 py-3">
          <div className="flex min-w-0 items-center gap-3">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src="/logo.jpg" alt="" width={40} height={40} className="h-10 w-10 shrink-0 rounded-md bg-white object-contain" />
            <span className="truncate text-base font-bold sm:text-lg">أكاديمية سفراء القرآن</span>
          </div>
          <div className="flex shrink-0 items-center gap-3">
            <div className="hidden text-left text-xs leading-tight sm:block">
              <div className="font-medium">{me.profile.full_name}</div>
              <div className="text-white/70">{roles.join('، ') || 'بلا دور إداري'}</div>
            </div>
            <SignOutButton className="rounded-lg border border-white/40 px-3 py-1.5 text-sm hover:bg-white/10" />
          </div>
        </div>
      </header>
      <div className="mx-auto max-w-6xl gap-6 px-4 py-6 lg:flex">
        <aside className="mb-4 shrink-0 lg:mb-0 lg:w-48">
          <div className="lg:sticky lg:top-4">
            <NavLinks items={items} />
          </div>
        </aside>
        <main className="min-w-0 flex-1">{children}</main>
      </div>
    </div>
  );
}
