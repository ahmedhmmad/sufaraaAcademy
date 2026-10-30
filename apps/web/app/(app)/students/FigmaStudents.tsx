// قائمة الطلاب بتصميم Figma (D72): نفس بيانات القائمة الحالية، والاختلاف في الشكل فقط. تُعرض في قالب figma.
import Link from 'next/link';
import { AcademyIcon } from '@/components/AcademyIcon';
import { formatQuarters } from '@/lib/quarters';

export interface FigmaStudentRow {
  id: string;
  name: string;
  login: string | null;
  center: string;
  circles: string[];
  status: string;
  quarters: number;
}

const STATUS: Record<string, { label: string; cls: string }> = {
  active: { label: 'نشط', cls: 'active' },
  suspended: { label: 'موقوف مؤقتاً', cls: 'paused' },
  left: { label: 'غادر', cls: 'paused' },
  graduated: { label: 'متخرج', cls: 'active' },
};

export function FigmaStudents({
  rows,
  centers,
  filters,
  createForm,
}: {
  rows: FigmaStudentRow[];
  centers: { id: string; name: string }[];
  filters: { q: string; center: string; status: string };
  createForm: React.ReactNode;
}) {
  const count = (s: string) => rows.filter((r) => r.status === s).length;
  const stats = [
    ['إجمالي الطلاب', rows.length, 'users', 'blue', 'سجلات الطلاب في مراكزك'],
    ['الطلاب النشطون', count('active'), 'check', 'green', 'مسجلون حالياً'],
    ['موقوفون مؤقتاً', count('suspended'), 'history', 'amber', 'قابلون لإعادة التفعيل'],
    ['المتخرجون', count('graduated'), 'award', 'gold', 'أنهوا خطتهم'],
  ] as const;
  return (
    <>
      <div className="page-heading">
        <div>
          <h1>الطلاب</h1>
          <span />
          <p>إدارة بيانات الطلاب وتسجيلاتهم وخططهم التعليمية</p>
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
      <section className="card" style={{ padding: 0, overflow: 'hidden' }}>
        <form className="grid gap-2 border-b border-[#e6e9f0] p-4 md:grid-cols-[2fr_1fr_1fr_auto]" method="get" action="/students">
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
          <select name="status" defaultValue={filters.status}>
            <option value="">كل الحالات</option>
            <option value="active">نشط</option>
            <option value="suspended">موقوف مؤقتاً</option>
            <option value="graduated">متخرج</option>
            <option value="left">غادر</option>
          </select>
          <button className="quick-button" type="submit">
            تصفية
          </button>
        </form>
        {rows.length ? (
          <div className="students-table-wrap">
            <table className="students-table" style={{ minWidth: 850 }}>
              <thead>
                <tr>
                  <th>الطالب</th>
                  <th>اسم الدخول</th>
                  <th>المركز</th>
                  <th>الحلقات</th>
                  <th>مستوى الحفظ</th>
                  <th>الحالة</th>
                  <th />
                </tr>
              </thead>
              <tbody>
                {rows.map((r) => {
                  const st = STATUS[r.status] ?? { label: r.status, cls: 'paused' };
                  const initials = r.name.split(' ').slice(0, 2).map((x) => x[0]).join('');
                  return (
                    <tr key={r.id}>
                      <td>
                        <Link className="student-name" href={`/students/${r.id}`} style={{ textDecoration: 'none', color: '#16203a' }}>
                          <span>{initials}</span>
                          <b>{r.name}</b>
                        </Link>
                      </td>
                      <td dir="ltr">{r.login ?? '—'}</td>
                      <td>{r.center}</td>
                      <td>{r.circles.join('، ') || 'غير مسجَّل'}</td>
                      <td>{formatQuarters(r.quarters)}</td>
                      <td>
                        <span className={`student-status ${st.cls}`}>
                          <i />
                          {st.label}
                        </span>
                      </td>
                      <td>
                        <div className="flex gap-1">
                          <Link className="open-student" href={`/students/${r.id}`} aria-label="فتح الملف">
                            <AcademyIcon name="external" size={15} />
                          </Link>
                          <Link className="open-student" href={`/students/${r.id}#student-details`} aria-label="تعديل البيانات">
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
              <AcademyIcon name="users" size={26} />
            </span>
            <b className="mt-4 block text-sm">لا توجد سجلات طلاب</b>
            <p className="mt-1 text-[10px] text-[#5b6478]">أضف أول طالب أو غيّر معايير البحث.</p>
          </div>
        )}
      </section>
    </>
  );
}
