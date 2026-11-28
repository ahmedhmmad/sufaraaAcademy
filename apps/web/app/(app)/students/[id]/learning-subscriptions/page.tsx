import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { ActivationForm, type EnrollmentOption } from './ActivationForm';

const emailStatus = {
  pending: 'بانتظار الإرسال',
  sending: 'جارٍ الإرسال',
  accepted: 'قبلتها خدمة البريد',
  rejected: 'تعذّر الإرسال',
  unknown: 'تحتاج مراجعة',
};

type Enrollment = EnrollmentOption & {
  can_activate: boolean;
  periods: { id: string; start: string; end: string; email_status: keyof typeof emailStatus }[];
};

export default async function LearningSubscriptionsPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase } = await requireSession();
  const { data, error } = await supabase.rpc('student_learning_subscription_admin', { p_student: id });
  if (error) throw new Error(error.message);
  const enrollments = (data ?? []) as Enrollment[];
  if (!enrollments.length) notFound();
  const today = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Africa/Cairo', dateStyle: 'short' }).format(new Date());
  const options = enrollments.filter((item) => item.can_activate && item.start_date <= today);
  const periods = enrollments.flatMap((item) => item.periods.map((period) => ({ ...period, course: item.course })))
    .sort((a, b) => b.start.localeCompare(a.start));

  return (
    <div className="space-y-5">
      <PageHeader title="اشتراكات التعلّم" />
      <Link href={`/students/${id}?tab=info`} className="text-sm font-bold text-navy hover:underline">العودة إلى ملف الطالب</Link>
      {options.length ? (
        <Card title="تفعيل اشتراك شهري"><ActivationForm studentId={id} today={today} options={options} /></Card>
      ) : <Empty>لا توجد تسجيلات قائمة مؤهلة للتفعيل.</Empty>}
      <Card title="سجل الاشتراكات">
        {periods.length ? (
          <Table head={['الدورة أو الحلقة', 'بداية الفترة', 'تاريخ الانتهاء', 'تأكيد البريد']}>
            {periods.map((period) => (
              <tr key={period.id}>
                <td className={td}>{period.course}</td>
                <td className={td}><bdi>{period.start}</bdi></td>
                <td className={td}><bdi>{period.end}</bdi></td>
                <td className={td}>{emailStatus[period.email_status]}</td>
              </tr>
            ))}
          </Table>
        ) : <Empty>لا توجد اشتراكات مسجّلة بعد.</Empty>}
      </Card>
    </div>
  );
}
