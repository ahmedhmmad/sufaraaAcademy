import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Card, Empty, PageHeader } from '@/components/ui';
import { SetUp } from '@/components/UpTarget';
import { courseCode, coursePrice } from '@/lib/learning-catalog';
import { publishedLearningCourses } from '@/lib/server/learning-catalog';
import { requireSession } from '@/lib/server/session';
import { ApplyForm } from './ApplyForm';

export default async function ApplyPage({ params }: { params: Promise<{ code: string }> }) {
  const { code } = await params;
  if (!courseCode.test(code)) notFound();
  const { supabase } = await requireSession();
  const [offers, profiles] = await Promise.all([publishedLearningCourses(), supabase.rpc('learning_application_options')]);
  const offer = offers.find((item) => item.code === code);
  if (!offer) notFound();
  if (profiles.error) throw new Error('Unable to load eligible student profiles');
  const students = (profiles.data ?? []) as { id: string; name: string }[];
  return (
    <div className="space-y-5">
      <SetUp href={`/elrean/catalog/${code}`} label="تفاصيل الدورة" />
      <PageHeader title="طلب الالتحاق" />
      <Card title={offer.title}>
        <p className="mb-4 text-sm font-bold text-gold-700">{coursePrice(offer, false)}</p>
        {students.length ? <ApplyForm code={code} students={students} pricing={offer.pricing} amount={offer.amount} currency={offer.currency} />
          : <Empty>يرتبط الطلب بملف طالب نشط. إذا لم يظهر اسم الطالب، تواصل مع إدارة الأكاديمية لربط ملفه بحسابك.</Empty>}
      </Card>
      <Link className="text-sm font-bold text-navy underline" href="/elrean/applications">متابعة طلبات التحاقي</Link>
    </div>
  );
}
