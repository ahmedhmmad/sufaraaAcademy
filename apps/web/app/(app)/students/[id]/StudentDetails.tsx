'use client';

import { AHKAM, CURRICULUM, DELIVERY } from '@/lib/labels';
import { Badge, btnGhost, Card } from '@/components/ui';
import { formatQuarters } from '@/lib/quarters';


export interface StudentDetailsData {
  full_name: string;
  gender: string;
  birth_date: string | null;
  national_id: string | null;
  /** محفوظ مشفراً (D82) */
  national_id_encrypted?: boolean;
  whatsapp: string | null;
  pii: boolean;
  curriculum: string | null;
  delivery_mode: string | null;
  memorized_juz: number | null;
  plan_quarters: number | null;
  plan_month: string | null;
  ahkam_courses: string[];
  /** D147: رقم ولي الأمر (كاملاً لمن يقرأ البيانات الشخصية)، وآخر 4 أرقام من الرقمين، وخطة الشهر السارية بالأرباع */
  guardian_phone?: string | null;
  whatsapp_last4?: string | null;
  guardian_phone_last4?: string | null;
  month_plan?: number | null;
  /** D148: للميلاد قيمة محفوظة؟ ونوع عمل الخطة، والمنجز منها هذا الشهر بالأرباع */
  birth_set?: boolean;
  plan_kind?: string | null;
  plan_done?: number;
}

// التسميات في lib/labels لتُقرأ من مكوّنات الخادم أيضاً
export { AHKAM, CURRICULUM, DELIVERY };

const monthLabel = (d: string | null) => (d ? new Date(`${d}T00:00:00Z`).toLocaleDateString('ar-EG', { month: 'long', year: 'numeric', timeZone: 'UTC' }) : null);

export function StudentDetailsCard({
  details,
  planDoneQuarters,
  placements,
  editHref,
}: {
  details: StudentDetailsData;
  /** D173: التعديل في الشاشة الموحَّدة (/students/[id]/edit)؛ النموذج القديم حُذف مع set_student_details (D175) */
  editHref?: string;
  planDoneQuarters: number;
  placements: { circle: string; center: string; teacher: string | null }[];
}) {
  const planPages = details.plan_quarters != null ? formatQuarters(details.plan_quarters) : null;
  const row = (label: string, value: string | null | undefined) => (
    <div className="flex justify-between gap-3">
      <dt className="shrink-0 text-ink-muted">{label}</dt>
      <dd className="text-end font-bold">{value || '—'}</dd>
    </div>
  );

  return (
    <Card title="بيانات الطالب" action={editHref ? <a href={editHref} className={btnGhost}>تعديل البيانات</a> : undefined}>
        <div className="space-y-4">
          <dl className="grid gap-x-8 gap-y-2 text-sm md:grid-cols-2">
            {row('اسم الطالب', details.full_name)}
            {row('النوع', details.gender === 'f' ? 'طالبة' : 'طالب')}
            {row('تاريخ الميلاد', details.pii ? details.birth_date : 'مخفي')}
            {row('رقم الهوية', details.national_id)}
            {row('رقم الواتساب', details.pii ? details.whatsapp : 'مخفي')}
            {row('طريقة الشرح', details.delivery_mode ? DELIVERY[details.delivery_mode] : null)}
            {row('عدد الأجزاء التي يحفظها', details.memorized_juz != null ? String(details.memorized_juz) : null)}
          </dl>
          <div className="rounded-xl border border-line bg-navy-50/50 p-3 text-sm">
            <div className="mb-1 font-bold text-primary-container">الخطة الشهرية الحالية</div>
            {planPages ? (
              <p>
                {planPages} في {monthLabel(details.plan_month) ?? 'الشهر غير محدد'}
                {details.plan_month ? (
                  <span className="ms-2 text-ink-muted">
                    · المنجز من الحفظ الجديد: <b className="text-primary-container">{formatQuarters(planDoneQuarters)}</b>
                  </span>
                ) : null}
              </p>
            ) : (
              <p className="text-ink-muted">لم تُحدَّد خطة بعد.</p>
            )}
          </div>
          <div>
            <div className="mb-1.5 text-sm font-bold text-primary-container">دورات الأحكام الحاصل عليها</div>
            {details.ahkam_courses.length ? (
              <div className="flex flex-wrap gap-1.5">
                {details.ahkam_courses.map((c) => (
                  <Badge key={c} tone="gold">
                    {AHKAM[c] ?? c}
                  </Badge>
                ))}
              </div>
            ) : (
              <p className="text-sm text-ink-muted">لا شيء</p>
            )}
          </div>
          <div>
            <div className="mb-1.5 text-sm font-bold text-primary-container">المحفظ والمركز والحلقة</div>
            {placements.length ? (
              <ul className="space-y-1 text-sm">
                {placements.map((p) => (
                  <li key={p.circle} className="flex flex-wrap justify-between gap-2">
                    <span className="font-bold">{p.circle}</span>
                    <span className="text-ink-muted">
                      {p.center} · {p.teacher ? `المحفظ: ${p.teacher}` : 'بلا معلم'}
                    </span>
                  </li>
                ))}
              </ul>
            ) : (
              <p className="text-sm text-ink-muted">غير مسجَّل في حلقة.</p>
            )}
          </div>
        </div>
    </Card>
  );
}
