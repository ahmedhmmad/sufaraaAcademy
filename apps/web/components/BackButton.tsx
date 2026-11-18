'use client';

import { usePathname, useRouter, useSearchParams } from 'next/navigation';
import { useEffect } from 'react';

// مسار التنقل داخل التطبيق في هذه الجلسة (التخطيط باقٍ بين التنقلات فتبقى القائمة): يُضاف كل عنوان جديد،
// والعودة إلى العنوان السابق (زر الرجوع أو زر المتصفح) تحذف الأخير؛ فالرجوع لا يخرج من التطبيق أبداً.
const trail: string[] = [];

/** الصفحة الأم لعنوان: آخر جزء منه يُحذف، والعرض المصفّى (?…) يعود إلى صفحته بلا تصفية */
function parentOf(path: string, hasQuery: boolean): string {
  if (hasQuery) return path;
  const parts = path.split('/').filter(Boolean);
  return parts.length > 1 ? `/${parts.slice(0, -1).join('/')}` : '/';
}

/**
 * زر «رجوع» أعلى كل صفحة متفرعة (طلب المالك 2026-11-18): يعود إلى الصفحة السابقة كما تنقّل المستخدم
 * (المراكز ← مركز ← دوراته ← دورة)، وإن فُتحت الصفحة من رابط مباشر فإلى الصفحة الأم.
 * لا يظهر في الصفحات الرئيسية للقائمة الجانبية (عنوان من جزء واحد بلا تصفية).
 */
export function BackButton() {
  const router = useRouter();
  const pathname = usePathname();
  const search = useSearchParams();
  const query = search.toString();
  const here = query ? `${pathname}?${query}` : pathname;
  useEffect(() => {
    if (trail[trail.length - 1] === here) return;
    if (trail[trail.length - 2] === here) trail.pop();
    else trail.push(here);
  }, [here]);

  const depth = pathname.split('/').filter(Boolean).length;
  if (depth < 2 && !query) return null;

  return (
    <div className="mb-3 print:hidden">
      <button
        type="button"
        onClick={() => (trail.length > 1 && trail[trail.length - 1] === here ? router.back() : router.push(parentOf(pathname, !!query)))}
        className="inline-flex items-center gap-1.5 rounded-full border border-line bg-white px-4 py-1.5 text-sm font-bold text-navy shadow-card hover:border-gold hover:text-gold-700"
      >
        <span aria-hidden>→</span> رجوع
      </button>
    </div>
  );
}
