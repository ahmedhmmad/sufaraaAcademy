import { LearningHeading } from '@/components/learning/LearningWorkspace';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Card, Empty } from '@/components/ui';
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
      <LearningHeading title="طلب الالتحاق" />
      <div className="grid items-start gap-5 lg:grid-cols-[minmax(0,1fr)_minmax(16rem,0.55fr)]">
        <Card title="بيانات طلب الالتحاق">
          {students.length ? <ApplyForm code={code} students={students} pricing={offer.pricing} amount={offer.amount} currency={offer.currency} />
            : <Empty>يرتبط الطلب بملف طالب نشط. إذا لم يظهر اسم الطالب، تواصل مع إدارة الأكاديمية لربط ملفه بحسابك.</Empty>}
        </Card>
        <aside className="rounded-2xl border border-line bg-white p-6">
          <h2 className="font-extrabold text-navy">ملخّص الطلب</h2>
          <p className="mt-3 text-lg font-extrabold text-navy">{offer.title}</p>
          <p className="mt-1 w-fit rounded-full bg-gold-soft px-3 py-1 text-sm font-bold text-gold-700">{coursePrice(offer, false)}</p>
          <Link className="mt-5 inline-flex min-h-11 items-center border-t border-line pt-2 text-sm font-bold text-navy underline" href="/elrean/applications">متابعة طلبات التحاقي</Link>
        </aside>
      </div>
    </div>
  );
}
