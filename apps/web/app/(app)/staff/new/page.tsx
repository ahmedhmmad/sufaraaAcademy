import { notFound, redirect } from 'next/navigation';
import { PageHeader } from '@/components/ui';
import { FigmaStaffNew } from '@/components/FigmaStaffNew';
import { centersWith, can } from '@/lib/me';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { getTemplate } from '@/lib/server/template';

/** إضافة عضو طاقم: صفحة كاملة بتصميم Figma. في القالب الكلاسيكي يُستعمل النموذج داخل قائمة الطاقم. */
export default async function NewStaffPage() {
  const { supabase, me } = await requireSession();
  if (!can(me, 'users.create_staff') && !can(me, 'centers.assign_supervisor')) notFound();
  if ((await getTemplate()) !== 'figma') redirect('/staff');

  const [{ data: centers }] = await checkedAll([supabase.from('centers').select('id, name').eq('active', true).order('name')]);
  const staffScope = centersWith(me, 'users.create_staff');
  const supScope = centersWith(me, 'centers.assign_supervisor');
  const allowed = (centers ?? []).filter((c) => staffScope === 'all' || staffScope.includes(c.id) || supScope === 'all' || supScope.includes(c.id));
  if (!allowed.length) notFound();

  return (
    <>
      <PageHeader title="إضافة معلم أو موظف" subtitle="إنشاء سجل وظيفي جديد ضمن نطاق المراكز المسموح لك بها" />
      <FigmaStaffNew centers={allowed} allowNoCenter={staffScope === 'all'} />
    </>
  );
}
