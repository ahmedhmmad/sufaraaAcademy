import Link from 'next/link';

/** تبويبات «المعلمون والطاقم»: القائمة، و«المسمّيات والمناصب» (D116) لمن يعدّل المسمّيات أو يمنح الأدوار، و«أرشيف المستخدمين» (D166) لمدير النظام */
export function StaffTabs({ current, showTitles, showArchive = false }: { current: 'list' | 'titles' | 'archive'; showTitles: boolean; showArchive?: boolean }) {
  if (!showTitles && !showArchive) return null;
  const cls = (on: boolean) =>
    `inline-flex min-h-11 items-center border-b-2 px-1 text-sm font-extrabold transition sm:px-2 ${on ? 'border-gold text-navy' : 'border-transparent text-ink-muted hover:text-navy'}`;
  return (
    <nav aria-label="أقسام الطاقم" className="mb-4 flex flex-wrap gap-x-4 border-b border-line sm:gap-x-6">
      <Link href="/staff" className={cls(current === 'list')} aria-current={current === 'list' ? 'page' : undefined}>
        الطاقم
      </Link>
      {showTitles ? (
        <Link href="/staff/titles" className={cls(current === 'titles')} aria-current={current === 'titles' ? 'page' : undefined}>
          المسمّيات والمناصب
        </Link>
      ) : null}
      {showArchive ? (
        <Link href="/staff/archive" className={cls(current === 'archive')} aria-current={current === 'archive' ? 'page' : undefined}>
          أرشيف المستخدمين
        </Link>
      ) : null}
    </nav>
  );
}
