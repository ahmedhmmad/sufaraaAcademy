import Link from 'next/link';

/** تبويبا «المعلمون والطاقم»: القائمة، و«المسمّيات والمناصب» (D116) لمن يعدّل المسمّيات أو يمنح الأدوار */
export function StaffTabs({ current, showTitles }: { current: 'list' | 'titles'; showTitles: boolean }) {
  if (!showTitles) return null;
  const cls = (on: boolean) =>
    `rounded-xl px-4 py-2 text-sm font-bold transition ${on ? 'bg-gold-gradient text-navy-900 shadow-sm' : 'text-primary-container hover:bg-navy-50'}`;
  return (
    <nav aria-label="أقسام الطاقم" className="mb-5 flex flex-wrap gap-2 rounded-2xl border border-line bg-white p-1.5 shadow-card">
      <Link href="/staff" className={cls(current === 'list')} aria-current={current === 'list' ? 'page' : undefined}>
        الطاقم
      </Link>
      <Link href="/staff/titles" className={cls(current === 'titles')} aria-current={current === 'titles' ? 'page' : undefined}>
        المسمّيات والمناصب
      </Link>
    </nav>
  );
}
