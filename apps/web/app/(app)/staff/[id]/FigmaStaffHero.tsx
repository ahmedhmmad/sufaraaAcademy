// ترويسة ملف العضو بتصميم Figma (D72): بنر كحلي، والأدوار والمراكز، وإدارة الحساب. البيانات من الصفحة نفسها.
import Link from 'next/link';
import { AcademyIcon } from '@/components/AcademyIcon';
import { AccountActions } from '@/components/AccountActions';

export function FigmaStaffHero({
  name,
  initials,
  login,
  phone,
  email,
  roles,
  centers,
  active,
  canReset,
  canToggle,
  isSelf,
  userId,
}: {
  name: string;
  initials: string;
  login: string | null;
  phone: string | null;
  email: string | null;
  roles: { key: string; label: string }[];
  centers: { id: string; name: string }[];
  active: boolean;
  canReset: boolean;
  canToggle: boolean;
  isSelf: boolean;
  userId: string;
}) {
  return (
    <>
      <div className="page-heading">
        <div>
          <h1>ملف العضو</h1>
          <span />
          <p>البيانات الشخصية والمهنية والأدوار والحلقات</p>
        </div>
      </div>
      <section className="relative overflow-hidden rounded-[18px] bg-gradient-to-l from-[#0a1838] to-[#0f2352] p-6 text-white shadow-[0_8px_28px_rgba(15,35,82,.12)] md:p-8">
        <div className="relative flex flex-col items-start gap-5 md:flex-row md:items-center">
          <div className="grid size-24 shrink-0 place-items-center rounded-2xl border border-white/20 bg-white/10 text-2xl font-extrabold text-[#e6c373] md:size-28">{initials}</div>
          <div className="min-w-0 flex-1">
            <div className="mb-2 flex flex-wrap items-center gap-2">
              {roles.map((r) => (
                <span key={r.key} className="badge badge-gold">
                  <i />
                  {r.label}
                </span>
              ))}
              <span className={`student-status ${active ? 'active' : 'paused'}`}>
                <i />
                {active ? 'نشط' : 'معطَّل'}
              </span>
            </div>
            <h2 className="m-0 text-2xl font-extrabold md:text-[28px]">{name}</h2>
            <p className="mt-2 flex flex-wrap items-center gap-x-5 gap-y-2 text-xs text-[#c6cfe1]">
              {centers.map((c) => (
                <Link key={c.id} href={`/centers/${c.id}`} className="flex items-center gap-1.5 text-[#c6cfe1] no-underline">
                  <AcademyIcon name="building" size={16} />
                  {c.name}
                </Link>
              ))}
              {phone ? (
                <span className="flex items-center gap-1.5" dir="ltr">
                  <AcademyIcon name="phone" size={16} />
                  {phone}
                </span>
              ) : null}
              {email ? <span dir="ltr">{email}</span> : null}
            </p>
          </div>
          <div className="w-full rounded-xl border border-white/15 bg-white/[.07] p-4 md:w-56">
            <small className="block text-[9px] text-[#c6cfe1]">اسم الدخول</small>
            <b className="mt-1 block text-sm" dir="ltr">
              {login ?? email ?? '—'}
            </b>
          </div>
        </div>
      </section>
      <section className="quick-actions-card">
        <Link href="/staff">
          <AcademyIcon name="teacher" /> كل الطاقم
        </Link>
        <Link href="#staff-attendance">
          <AcademyIcon name="trend" /> سجل الحضور
        </Link>
      </section>
      {isSelf ? null : (
        <section className="card">
          <AccountActions userId={userId} login={login ?? email ?? ''} active={active} canReset={canReset} canToggle={canToggle} />
        </section>
      )}
    </>
  );
}
