import { notFound, redirect } from 'next/navigation';
import { PageHeader } from '@/components/ui';
import { can, centersWith } from '@/lib/me';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { getTemplate } from '@/lib/server/template';
import { FigmaStudentNew } from './FigmaStudentNew';

/** إضافة طالب: صفحة كاملة بتصميم Figma (D76). في القالب الكلاسيكي تُستعمل النموذج داخل قائمة الطلاب. */
export default async function NewStudentPage() {
  const { supabase, me } = await requireSession();
  if (!can(me, 'users.create_student')) notFound();
  if ((await getTemplate()) !== 'figma') redirect('/students');

  const [{ data: centers }, { data: circles }] = await checkedAll([
    supabase.from('centers').select('id, name').eq('active', true).order('name'),
    supabase.from('circles').select('id, name, center_id, centers(name)').eq('active', true).order('name'),
  ]);
  const scope = centersWith(me, 'users.create_student');
  const allowed = (centers ?? []).filter((c) => scope === 'all' || scope.includes(c.id));
  const circleRows = (circles ?? [])
    .filter((c) => allowed.some((x) => x.id === c.center_id))
    .map((c) => ({ id: c.id as string, name: c.name as string, center: c.center_id as string }));

  return (
    <>
      <PageHeader title="إضافة طالب" subtitle="إنشاء ملف شخصي وتعليمي جديد ضمن سجلات الأكاديمية" />
      <FigmaStudentNew centers={allowed} circles={circleRows} />
    </>
  );
}
