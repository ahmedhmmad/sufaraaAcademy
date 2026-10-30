// قائمة الطاقم والمعلمين بتصميم Figma (D72): نفس البيانات، والاختلاف في الشكل. تُعرض في قالب figma.
import Link from 'next/link';
import { AcademyIcon } from '@/components/AcademyIcon';
import { ROLE_LABELS_AR } from '@/lib/gate';

export interface FigmaStaffRow {
  membershipId: string;
  userId: string;
  name: string;
  login: string | null;
  role: string;
  center: string;
  centerId: string | null;
  active: boolean;
}

export function FigmaStaff({
  rows,
  globals,
  centers,
  filters,
  counts,
  createForm,
}: {
  rows: FigmaStaffRow[];
  globals: { name: string; login: string | null; role: string }[];
  centers: { id: string; name: string }[];
  filters: { q: string; center: string; role: string };
  counts: { teachers: number; supervisors: number; staff: number; globals: number };
  createForm: React.ReactNode;
}) {
  const stats = [
    ['المعلمون', counts.teachers, 'teacher', 'green', 'معلمو المراكز النشطون'],
    ['مشرفو المراكز', counts.supervisors, 'building', 'gold', 'مشرف مركز واحد على الأقل'],
    ['الموظفون', counts.staff, 'users', 'blue', 'إداريون في المراكز'],
    ['أدوار الأكاديمية العامة', counts.globals, 'settings', 'amber', 'صلاحيات على كل المراكز'],
  ] as const;
  return (
    <>
      <div className="page-heading">
        <div>
          <h1>الطاقم والمعلمون</h1>
          <span />
          <p>المعلمون والمشرفون والموظفون في مراكز الأكاديمية</p>
        </div>
        {createForm}
      </div>
      <div className="stat-grid department-stats">
        {stats.map(([label, value, icon, tone, note]) => (
          <article className="stat-card" key={label}>
            <span className={`stat-icon ${tone}`}>
              <AcademyIcon name={icon} />
            </span>
            <div>
              <p>{label}</p>
              <strong>{value}</strong>
              <small>{note}</small>
            </div>
          </article>
        ))}
      </div>
      {globals.length ? (
        <section className="card" style={{ marginBottom: 16 }}>
          <h2 className="m-0 text-base font-extrabold">أدوار الأكاديمية العامة</h2>
          <ul className="mt-3 grid gap-2 md:grid-cols-2">
            {globals.map((g, i) => (
              <li key={`${g.name}-${g.role}-${i}`} className="flex items-center justify-between rounded-xl border border-[#e6e9f0] p-3 text-xs">
                <b>{g.name}</b>
                <span className="badge badge-navy">
                  <i />
                  {ROLE_LABELS_AR[g.role] ?? g.role}
                </span>
              </li>
            ))}
          </ul>
        </section>
      ) : null}
      <section className="card" style={{ padding: 0, overflow: 'hidden' }}>
        <form className="grid gap-2 border-b border-[#e6e9f0] p-4 md:grid-cols-[2fr_1fr_1fr_auto]" method="get" action="/staff">
          <label className="relative">
            <span className="absolute right-3 top-3 text-[#5b6478]">
              <AcademyIcon name="search" size={17} />
            </span>
            <input className="w-full pr-10" name="q" defaultValue={filters.q} placeholder="الاسم أو اسم الدخول..." />
          </label>
          <select name="center" defaultValue={filters.center}>
            <option value="">كل المراكز</option>
            {centers.map((c) => (
              <option value={c.id} key={c.id}>
                {c.name}
              </option>
            ))}
          </select>
          <select name="role" defaultValue={filters.role}>
            <option value="">كل الأدوار</option>
            <option value="teacher">معلم</option>
            <option value="center_supervisor">مشرف مركز</option>
            <option value="staff">موظف</option>
          </select>
          <button className="quick-button" type="submit">
            تصفية
          </button>
        </form>
        {rows.length ? (
          <div className="students-table-wrap">
            <table className="students-table" style={{ minWidth: 760 }}>
              <thead>
                <tr>
                  <th>العضو</th>
                  <th>اسم الدخول</th>
                  <th>الدور</th>
                  <th>المركز</th>
                  <th>الحالة</th>
                  <th />
                </tr>
              </thead>
              <tbody>
                {rows.map((r) => {
                  const initials = r.name.split(' ').slice(0, 2).map((x) => x[0]).join('');
                  return (
                    <tr key={r.membershipId}>
                      <td>
                        <Link className="student-name" href={`/staff/${r.userId}`} style={{ textDecoration: 'none', color: '#16203a' }}>
                          <span>{initials}</span>
                          <b>{r.name}</b>
                        </Link>
                      </td>
                      <td dir="ltr">{r.login ?? '—'}</td>
                      <td>{ROLE_LABELS_AR[r.role] ?? r.role}</td>
                      <td>{r.center}</td>
                      <td>
                        <span className={`student-status ${r.active ? 'active' : 'paused'}`}>
                          <i />
                          {r.active ? 'نشط' : 'معطَّل'}
                        </span>
                      </td>
                      <td>
                        <Link className="open-student" href={`/staff/${r.userId}`} aria-label="فتح الملف">
                          <AcademyIcon name="external" size={15} />
                        </Link>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        ) : (
          <div className="p-12 text-center">
            <b className="block text-sm">لا توجد نتائج مطابقة</b>
            <p className="mt-1 text-[10px] text-[#5b6478]">غيّر معايير البحث أو أضف عضواً جديداً.</p>
          </div>
        )}
      </section>
    </>
  );
}
