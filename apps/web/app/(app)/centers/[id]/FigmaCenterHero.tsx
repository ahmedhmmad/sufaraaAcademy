// ترويسة المركز بتصميم Figma (D74): بنر كحلي بالبلد والعملة والمنطقة الزمنية والإحصاءات.
import Link from 'next/link';
import { AcademyIcon } from '@/components/AcademyIcon';

export function FigmaCenterHero({
  name,
  country,
  currency,
  timezone,
  students,
  circles,
  courses,
  staff,
  backHref,
}: {
  name: string;
  country: string;
  currency: string;
  timezone: string;
  students: number;
  circles: number;
  courses: number;
  staff: number;
  backHref: string;
}) {
  const stats: [string, number, 'users' | 'book' | 'academy' | 'teacher'][] = [
    ['الطلاب النشطون', students, 'users'],
    ['حلقات التحفيظ', circles, 'book'],
    ['الدورات', courses, 'academy'],
    ['الطاقم', staff, 'teacher'],
  ];
  return (
    <>
      <div className="page-heading">
        <div>
          <h1>المركز</h1>
          <span />
          <p>بيانات المركز وحلقاته ودوراته وطاقمه</p>
        </div>
        <Link className="secondary-button" href={backHref}>
          مراكز الأكاديمية
        </Link>
      </div>
      <section className="relative overflow-hidden rounded-[18px] bg-gradient-to-l from-[#0a1838] to-[#0f2352] p-6 text-white shadow-[0_8px_28px_rgba(15,35,82,.12)] md:p-8">
        <div className="relative flex flex-col gap-5 md:flex-row md:items-center md:justify-between">
          <div>
            <h2 className="m-0 text-2xl font-extrabold md:text-[28px]">{name}</h2>
            <p className="mt-2 flex flex-wrap items-center gap-x-5 gap-y-2 text-xs text-[#c6cfe1]">
              <span className="flex items-center gap-1.5">
                <AcademyIcon name="building" size={16} />
                {country}
              </span>
              <span>العملة: {currency}</span>
              <span dir="ltr">{timezone}</span>
            </p>
          </div>
        </div>
      </section>
      <div className="stat-grid department-stats">
        {stats.map(([label, value, icon]) => (
          <article className="stat-card" key={label}>
            <span className="stat-icon blue">
              <AcademyIcon name={icon} />
            </span>
            <div>
              <p>{label}</p>
              <strong>{value}</strong>
            </div>
          </article>
        ))}
      </div>
    </>
  );
}
