import { notFound, redirect } from 'next/navigation';
import { PageHeader } from '@/components/ui';
import { FigmaStaffCreate } from '@/components/FigmaForms';
import { centersWith, can } from '@/lib/me';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { getTemplate } from '@/lib/server/template';

/** إضافة عضو طاقم: صفحة كاملة بتصميم Figma. في القالب الكلاسيكي تُستعمل النموذج داخل قائمة الطاقم. */
export default async function NewStaffPage() {
  const { supabase, me } = await requireSession();
  if (!can(me, 'users.create_staff') && !can(me, 'centers.assign_supervisor')) notFound();
  if ((await getTemplate()) !== 'figma') redirect('/staff');

  const [{ data: centers }] = await checkedAll([supabase.from('centers').select('id, name').eq('active', true).order('name')]);
  const staffScope = centersWith(me, 'users.create_staff');
  const supScope = centersWith(me, 'centers.assign_supervisor');
  const allowed = (centers ?? []).filter((c) => staffScope === 'all' || staffScope.includes(c.id) || supScope === 'all' || supScope.includes(c.id));
  const roles: ('teacher' | 'center_supervisor' | 'staff')[] = [];
  if (can(me, 'users.create_staff')) roles.push('teacher', 'staff');
  if (can(me, 'centers.assign_supervisor')) roles.push('center_supervisor');
  if (!roles.length || !allowed.length) notFound();

  return (
    <>
      <PageHeader title="إضافة عضو طاقم" subtitle="إنشاء حساب معلم أو موظف ضمن مركز" />
      <FigmaStaffCreate centers={allowed} roles={roles} initialOpen />
    </>
  );
}
