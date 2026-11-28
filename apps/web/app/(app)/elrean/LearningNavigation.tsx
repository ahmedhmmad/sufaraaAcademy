'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { LearningIcon, type LearningIconName } from '@/components/learning/LearningIcon';

const learningTabs: { href: string; label: string; icon: LearningIconName }[] = [
  { href: '/elrean/my-courses', label: 'دوراتي', icon: 'book' },
  { href: '/elrean/applications', label: 'طلبات التحاقي', icon: 'people' },
];
const managementTabs: { href: string; label: string; icon: LearningIconName }[] = [
  { href: '/elrean/applications/manage', label: 'طلبات الالتحاق', icon: 'people' },
  { href: '/elrean/catalog/manage', label: 'عروض الدورات', icon: 'book' },
  { href: '/elrean/schedule/manage', label: 'جداول المجموعات', icon: 'calendar' },
  { href: '/elrean/settings', label: 'إعدادات اللقاءات', icon: 'settings' },
];

export function LearningNavigation({ administrator }: { administrator: boolean }) {
  const path = usePathname();
  return (
    <nav aria-label="أقسام التعلّم الإلكتروني" className="flex flex-wrap gap-1 rounded-2xl border border-line bg-white p-2">
      {[
        { href: '/elrean', label: 'التعلّم الإلكتروني', icon: 'book' as const },
        ...(administrator ? managementTabs : learningTabs),
        { href: '/elrean/schedule', label: 'مواعيد التعلّم', icon: 'calendar' as const },
      ].map(({ href, label, icon }) => {
        const selected = path === href;
        return (
          <Link key={href} href={href} aria-current={selected ? 'page' : undefined}
            className={`inline-flex min-h-11 items-center gap-2 rounded-xl border px-3 text-sm font-extrabold ${selected ? 'border-gold bg-gold-soft text-navy' : 'border-transparent text-ink-muted hover:bg-navy-50 hover:text-navy'}`}>
            <LearningIcon name={icon} size={17} /> {label}
          </Link>
        );
      })}
    </nav>
  );
}
