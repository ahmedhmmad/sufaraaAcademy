// قائمة المعلمين والطاقم بتصميم Figma (src/app/(frontend)/staff/page.tsx في مشروع التصميم).
import Link from 'next/link';
import { AcademyIcon } from '@/components/AcademyIcon';

export const FIGMA_ROLE_LABEL: Record<string, string> = {
  teacher: 'معلم رئيسي',
  center_supervisor: 'مشرف',
  staff: 'موظف',
};

export interface FigmaStaffRow {
  membershipId: string;
  userId: string;
  name: string;
  phone: string | null;
  role: string;
  center: string;
  circleCount: number;
  studentCount: number;
  active: boolean;
}

export function FigmaStaff({
  rows,
  centers,
  filters,
  counts,
  createForm,
  exportHref,
}: {
  rows: FigmaStaffRow[];
  centers: { id: string; name: string }[];
  filters: { q: string; center: string; role: string; status: string };
  counts: { total: number; active: number; inactive: number; withCircles: number };
  createForm: React.ReactNode;
  exportHref: string | null;
}) {
  const stats = [
    ['إجمالي المعلمين والطاقم', counts.total, 'users', 'blue', 'سجل فعلي'],
    ['المعلمون النشطون', counts.active, 'check', 'green', 'على رأس العمل'],
    ['غير النشطين والموقوفون', counts.inactive, 'history', 'amber', 'يحتاجون متابعة'],
    ['لديهم حلقات مسندة', counts.withCircles, 'book', 'gold', 'رئيسيون أو مساعدون'],
  ] as const;
  return (
    <>
      <div className="page-heading">
        <div>
          <h1>المعلمون والطاقم</h1>
          <span />
          <p>إدارة بيانات المعلمين والموظفين ومتابعة إسناداتهم</p>
        </div>
        <div className="flex flex-wrap gap-2">
          {exportHref ? (
            <Link className="inline-flex min-h-10 items-center gap-2 rounded-xl border border-[#cbd2e1] bg-white px-4 text-[11px] font-bold text-[#0f2352]" href={exportHref}>
              <AcademyIcon name="external" size={16} /> تصدير القائمة
            </Link>
          ) : null}
          {createForm}
        </div>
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

      <section className="card" style={{ padding: 0, overflow: 'hidden' }}>
        <form action="/staff" className="grid gap-2 border-b border-[#e6e9f0] p-4 md:grid-cols-2 xl:grid-cols-[2fr_1fr_1fr_1fr_auto]">
          <label className="relative">
            <span className="pointer-events-none absolute right-3 top-3 text-[#5b6478]">
              <AcademyIcon name="search" size={17} />
            </span>
            <input className="w-full pr-10" name="q" defaultValue={filters.q} placeholder="ابحث بالاسم أو رقم الهاتف..." />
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
            <option value="">كل الأدوار الوظيفية</option>
            {Object.entries(FIGMA_ROLE_LABEL).map(([value, label]) => (
              <option value={value} key={value}>
                {label}
              </option>
            ))}
          </select>
          <select name="status" defaultValue={filters.status}>
            <option value="">كل الحالات</option>
            <option value="active">نشط</option>
            <option value="inactive">غير نشط</option>
          </select>
          <button className="quick-button" type="submit">
            تطبيق الفلاتر
          </button>
        </form>

        {rows.length ? (
          <div className="students-table-wrap">
            <table className="students-table" style={{ minWidth: 1050 }}>
              <thead>
                <tr>
                  <th>المعلم أو الموظف</th>
                  <th>الدور الوظيفي</th>
                  <th>المركز</th>
                  <th>الحلقات</th>
                  <th>الطلاب</th>
                  <th>رقم الهاتف</th>
                  <th>الحالة</th>
                  <th>الإجراءات</th>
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
                      <td>{FIGMA_ROLE_LABEL[r.role] ?? r.role}</td>
                      <td>{r.center}</td>
                      <td>
                        <b>{r.circleCount}</b>
                      </td>
                      <td>
                        <b>{r.studentCount}</b>
                      </td>
                      <td dir="ltr">{r.phone || '—'}</td>
                      <td>
                        <span className={`student-status ${r.active ? 'active' : 'paused'}`}>
                          <i />
                          {r.active ? 'نشط' : 'غير نشط'}
                        </span>
                      </td>
                      <td>
                        <div className="flex gap-1">
                          <Link className="open-student" href={`/staff/${r.userId}`} title="عرض الملف">
                            <AcademyIcon name="external" size={15} />
                          </Link>
                          <Link className="open-student" href={`/staff/${r.userId}#staff-details`} title="تعديل">
                            <AcademyIcon name="edit" size={15} />
                          </Link>
                        </div>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        ) : (
          <div className="p-12 text-center">
            <span className="mx-auto grid size-14 place-items-center rounded-2xl bg-[#eef2fb] text-[#0f2352]">
              <AcademyIcon name="teacher" size={26} />
            </span>
            <b className="mt-4 block text-sm">لا توجد سجلات مطابقة</b>
            <p className="mt-1 text-[10px] text-[#5b6478]">جرّب تغيير معايير البحث أو أضف أول معلم إلى النظام.</p>
          </div>
        )}
      </section>
    </>
  );
}
