'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { useUp } from './UpTarget';

// صفحات رئيسية في القائمة الجانبية وإن كان عنوانها من جزأين (أقسام الحلقات، والتقارير)
const ROOTS = [/^\/sections\/[^/]+$/, /^\/reports\/[^/]+$/];

/** المستوى الأعلى من العنوان وحده: آخر جزء منه يُحذف */
function parentOf(path: string): string {
  const parts = path.split('/').filter(Boolean);
  return parts.length > 1 ? `/${parts.slice(0, -1).join('/')}` : '/';
}

/**
 * زر «رجوع» أعلى كل صفحة متفرعة (طلب المالك 2026-11-18): يصعد **مستوى واحداً** في ترتيب الموقع، لا إلى الصفحة السابقة:
 * الدورة ← مركزها (تبويب الدورات) ← المراكز؛ الطالب ← الطلاب. الصفحة تعلن مستواها الأعلى (SetUp، عبر EntityHero)،
 * وإلا فالأعلى من عنوانها. لا يظهر في صفحات القائمة الجانبية الرئيسية.
 */
export function BackButton() {
  const pathname = usePathname();
  const declared = useUp();
  const depth = pathname.split('/').filter(Boolean).length;
  // تبويبات الصفحة وتصفيتها (?…) في المستوى نفسه، فلا زر إلا إن أعلنت الصفحة مستواها الأعلى
  if (!declared && (depth < 2 || ROOTS.some((r) => r.test(pathname)))) return null;
  const up = declared ?? { href: parentOf(pathname), label: '' };

  return (
    <div className="mb-3 print:hidden">
      <Link
        href={up.href}
        className="inline-flex items-center gap-1.5 rounded-full border border-line bg-white px-4 py-1.5 text-sm font-bold text-navy shadow-card hover:border-gold hover:text-gold-700"
      >
        <span aria-hidden>→</span> رجوع{up.label ? ` إلى ${up.label.replace(/^←\s*/, '')}` : ''}
      </Link>
    </div>
  );
}
