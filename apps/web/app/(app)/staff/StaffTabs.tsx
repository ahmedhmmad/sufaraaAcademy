import Link from 'next/link';

/** تبويبات «المعلمون والطاقم»: القائمة، و«المسمّيات والمناصب» (D116) لمن يعدّل المسمّيات أو يمنح الأدوار، و«أرشيف المستخدمين» (D166) لمدير النظام */
export function StaffTabs({ current, showTitles, showArchive = false }: { current: 'list' | 'titles' | 'archive'; showTitles: boolean; showArchive?: boolean }) {
  if (!showTitles && !showArchive) return null;
  const cls = (on: boolean) =>
    `rounded-xl px-4 py-2 text-sm font-bold transition ${on ? 'bg-gold-gradient text-navy-900 shadow-sm' : 'text-primary-container hover:bg-navy-50'}`;
  return (
    <nav aria-label="أقسام الطاقم" className="mb-5 flex flex-wrap gap-2 rounded-2xl border border-line bg-white p-1.5 shadow-card">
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
