import Link from 'next/link';
import { notFound } from 'next/navigation';
import { ListHeader } from '@/components/ListKit';
import { Section } from '@/components/PageKit';
import { Empty } from '@/components/ui';
import { centersWith } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { ReviewClient, type ReviewItem } from './ReviewClient';

/** مراجعة صفوف استيراد الطلاب المحجوزة (D184، spec/77): لكل صف اقتراح الحل وصندوق التصحيح. */
export default async function ImportReviewPage() {
  const { supabase, me } = await requireSession();
  const manage = centersWith(me, 'students.manage');
  const create = centersWith(me, 'users.create_student');
  const any = [manage, create].some((s) => s === 'all' || s.length > 0);
  if (!any) notFound();

  const { data, error } = await supabase
    .from('student_import_review')
    .select('id, row_no, category, reason, display, candidates')
    .eq('status', 'open')
    .order('category')
    .order('row_no');
  if (error) throw new Error(error.message);
  const items = (data ?? []) as unknown as ReviewItem[];

  return (
    <div className="space-y-6">
      <ListHeader title="مراجعة صفوف الاستيراد المحجوزة" subtitle="صفوف لم يُنشأ لها حساب ولم تُحدَّث لأنها تشبه طالباً قائماً أو ينقصها ما يلزم" />
      <p className="text-sm">
        <Link href="/import?tab=form" className="font-bold text-navy underline">
          ← العودة إلى الاستيراد
        </Link>
      </p>
      <Section title={`المفتوحة (${items.length})`} subtitle="اختر لكل صف: ربط بقائم، أو إنشاء جديد بالكلمة الافتراضية، أو تخطٍّ">
        {items.length ? <ReviewClient items={items} /> : <Empty>لا صفوف محجوزة. كل ما حُجز حُسم.</Empty>}
      </Section>
    </div>
  );
}
