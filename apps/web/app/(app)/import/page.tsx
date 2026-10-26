import { Notice, PageHeader } from '@/components/ui';
import { centersWith } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { notFound } from 'next/navigation';
import { ImportClient } from './ImportClient';

export default async function ImportPage() {
  const { supabase, me } = await requireSession();
  const students = centersWith(me, 'users.create_student');
  const staff = centersWith(me, 'users.create_staff');
  if (!students.length && !staff.length) notFound();
  const { data: centers, error } = await supabase.from('centers').select('id, name').order('name');
  if (error) throw new Error(error.message);
  const pick = (scope: 'all' | string[]) => (centers ?? []).filter((c) => scope === 'all' || scope.includes(c.id));
  return (
    <>
      <PageHeader title="الاستيراد من Excel" subtitle="أضف طلاباً أو معلمين دفعة واحدة. يُتحقق من الملف كاملاً قبل أي إنشاء" />
      <Notice>كلمات المرور المؤقتة تُولَّد لكل حساب وتظهر مرة واحدة في نهاية الاستيراد، ولا تُرسل بأي وسيلة. سلّمها لأصحابها مباشرة.</Notice>
      <div className="mt-4">
        <ImportClient studentCenters={pick(students)} teacherCenters={pick(staff)} />
      </div>
    </>
  );
}
