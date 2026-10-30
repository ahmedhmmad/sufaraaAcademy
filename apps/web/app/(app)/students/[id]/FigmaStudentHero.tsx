// ترويسة ملف الطالب بتصميم Figma (D72): بنر كحلي، وحالة، وروابط سريعة. البيانات من الصفحة نفسها، والتعديل في البطاقة أدناه.
import Link from 'next/link';
import { AcademyIcon } from '@/components/AcademyIcon';

const STATUS: Record<string, { label: string; cls: string }> = {
  active: { label: 'نشط', cls: 'active' },
  suspended: { label: 'موقوف مؤقتاً', cls: 'paused' },
  left: { label: 'غادر', cls: 'paused' },
  graduated: { label: 'متخرج', cls: 'active' },
};

export function FigmaStudentHero({
  name,
  initials,
  login,
  status,
  center,
  centerId,
  circles,
  teacher,
  joined,
  studentId,
  canManage,
  memorizedPages,
  memorizedParts,
}: {
  name: string;
  initials: string;
  login: string | null;
  status: string;
  center: string;
  centerId: string;
  circles: { id: string; name: string }[];
  teacher: string | null;
  joined: string;
  studentId: string;
  canManage: boolean;
  memorizedPages: number;
  memorizedParts: number;
}) {
  const st = STATUS[status] ?? { label: status, cls: 'paused' };
  return (
    <>
      <div className="page-heading">
        <div>
          <h1>بيانات الطالب</h1>
          <span />
          <p>الملف التعريفي والإداري والتعليمي للطالب</p>
        </div>
      </div>
      <section className="relative overflow-hidden rounded-[18px] bg-gradient-to-l from-[#0a1838] to-[#0f2352] p-6 text-white shadow-[0_8px_28px_rgba(15,35,82,.12)] md:p-8">
        <div className="relative flex flex-col items-start gap-5 md:flex-row md:items-center">
          <div className="grid size-24 shrink-0 place-items-center rounded-2xl border border-white/20 bg-white/10 text-2xl font-extrabold text-[#e6c373] md:size-28">
            {initials}
          </div>
          <div className="min-w-0 flex-1">
            <div className="mb-2 flex flex-wrap items-center gap-2">
              <span className={`student-status ${st.cls}`}>
                <i />
                {st.label}
              </span>
            </div>
            <h2 className="m-0 text-2xl font-extrabold md:text-[28px]">{name}</h2>
            <p className="mt-2 flex flex-wrap items-center gap-x-5 gap-y-2 text-xs text-[#c6cfe1]">
              <span className="flex items-center gap-1.5">
                <AcademyIcon name="building" size={16} />
                {center}
              </span>
              <span className="flex items-center gap-1.5">
                <AcademyIcon name="book" size={16} />
                {circles.map((c) => c.name).join('، ') || 'غير مسجَّل في حلقة'}
              </span>
              <span className="flex items-center gap-1.5">
                <AcademyIcon name="teacher" size={16} />
                {teacher ?? 'لم يُعيَّن معلم'}
              </span>
            </p>
          </div>
          <div className="w-full rounded-xl border border-white/15 bg-white/[.07] p-4 md:w-56">
            <small className="block text-[9px] text-[#c6cfe1]">اسم الدخول</small>
            <b className="mt-1 block text-sm" dir="ltr">
              {login ?? '—'}
            </b>
            <small className="mt-3 block text-[9px] text-[#c6cfe1]">تاريخ الالتحاق</small>
            <b className="mt-1 block text-xs">{joined}</b>
            <small className="mt-3 block text-[9px] text-[#c6cfe1]">المحفوظ</small>
            <b className="mt-1 block text-xs">
              {memorizedParts} جزءاً · {memorizedPages} صفحة
            </b>
          </div>
        </div>
      </section>

      <section className="quick-actions-card">
        {canManage ? (
          <Link className="detail-primary" href="#student-details">
            <AcademyIcon name="edit" /> تعديل بيانات الطالب
          </Link>
        ) : null}
        <Link href="#education-history">
          <AcademyIcon name="trend" /> متابعة الحفظ والإنجاز
        </Link>
        {circles[0] ? (
          <Link href={`/circles/${circles[0].id}`}>
            <AcademyIcon name="teacher" /> عرض الحلقة والمحفّظ
          </Link>
        ) : (
          <span>
            <AcademyIcon name="teacher" /> لا توجد حلقة مرتبطة
          </span>
        )}
        <Link href={`/centers/${centerId}`}>
          <AcademyIcon name="building" /> فتح صفحة المركز
        </Link>
        <Link href="#education-history">
          <AcademyIcon name="history" /> عرض السجل التعليمي
        </Link>
      </section>
    </>
  );
}
