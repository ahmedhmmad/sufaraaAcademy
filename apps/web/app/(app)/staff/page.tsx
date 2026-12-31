import Link from 'next/link';
import { primaryLink } from '@/components/ListKit';
import { StaffCreateForm } from '@/components/StaffCreateForm';
import { circleLabel } from '@/lib/circle-label';
import { can, centersWith } from '@/lib/me';
import { checkedAll } from '@/lib/server/query';
import { getRoleTitles } from '@/lib/server/role-titles';
import { requireSession } from '@/lib/server/session';
import type { TeachingKind } from '@/lib/server/teaching-kinds';
import { getTemplate } from '@/lib/server/template';
import { buildStaffRows, countAr, filtersFromParams, matchesRole, type StaffSource } from '@/lib/staff-directory';
import { StaffDirectory, type AssignableCircle } from './StaffDirectory';
import { StaffTabs } from './StaffTabs';

/** «المعلمون والطاقم» بتصميم المالك من فيجما (spec/138): قائمة واحدة لكل الطاقم، والتصفية في المتصفح. */
export default async function StaffPage({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  const assignCenters = centersWith(me, 'circles.manage');
  const [titles, template] = await Promise.all([getRoleTitles(supabase), getTemplate()]);

  const [{ data: members }, { data: centers }, { data: globals }, { data: accounts }] = await checkedAll([
    supabase.from('center_memberships').select('user_id, role, centers(id, name), profiles(full_name, username, email, phone, active)').eq('active', true),
    supabase.from('centers').select('id, name').eq('active', true).order('name'),
    supabase.from('user_global_roles').select('user_id, role, profiles(full_name, username, email, phone, active)'),
    supabase.from('profiles').select('id, full_name, username, email, phone, active').eq('account_kind', 'staff').is('archived_at', null).limit(5000),
  ]);

  const userIds = [...new Set((members ?? []).map((m) => m.user_id as string))];
  const teacherIds = [...new Set((members ?? []).filter((m) => m.role === 'teacher').map((m) => m.user_id as string))];
  const [{ data: teaching }, { data: assignable }] = await checkedAll([
    supabase.from('circle_teachers').select('user_id, circle_id, circles(name, group_note, type)').in('user_id', userIds).is('valid_to', null),
    assignCenters === 'all'
      ? supabase.from('circles').select('id, name, group_note, type, center_id, centers(name)').eq('active', true).order('name')
      : supabase.from('circles').select('id, name, group_note, type, center_id, centers(name)').eq('active', true).in('center_id', assignCenters).order('name'),
  ]);
  const circleIds = [...new Set((teaching ?? []).map((t) => t.circle_id as string))];
  const [[{ data: enrollments }], { data: kinds }] = await Promise.all([
    checkedAll([supabase.from('enrollments').select('circle_id').in('circle_id', circleIds).eq('status', 'active')]),
    // صفة كل معلم (spec/125) بنداء واحد؛ تعذّر القراءة يُظهر القائمة بلا صفات
    supabase.rpc('teaching_kinds_list', { p_users: teacherIds }),
  ]);

  const rows = buildStaffRows({
    members: (members ?? []) as StaffSource['members'],
    globals: (globals ?? []) as StaffSource['globals'],
    accounts: (accounts ?? []) as StaffSource['accounts'],
    teaching: (teaching ?? []) as StaffSource['teaching'],
    enrollments: (enrollments ?? []) as StaffSource['enrollments'],
    kinds: (kinds ?? {}) as Record<string, TeachingKind[]>,
  });

  // المراكز التي يجوز الإنشاء فيها والأدوار المسموحة (للعرض: الفرض في القاعدة).
  // مشرف المركز يُعيَّن من بطاقته في صفحة المركز (D101)، لا من إنشاء الحساب.
  const staffScope = centersWith(me, 'users.create_staff');
  const supScope = centersWith(me, 'centers.assign_supervisor');
  const creatable = (centers ?? []).filter((c) => staffScope === 'all' || staffScope.includes(c.id) || supScope === 'all' || supScope.includes(c.id));
  const canCreate = can(me, 'users.create_staff') && creatable.length > 0;
  const showTitles = can(me, 'role_titles.manage') || can(me, 'roles.assign_global') || can(me, 'centers.assign_supervisor');

  return (
    <div>
      <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-[28px] font-extrabold leading-tight text-navy">المعلمون والطاقم</h1>
          <p className="mt-1 text-sm text-ink-muted">
            {[
              countAr(rows.filter((r) => matchesRole(r, 'teacher')).length, 'معلم', 'معلمان', 'معلمين', 'معلماً'),
              countAr(rows.filter((r) => matchesRole(r, 'center_supervisor')).length, 'مشرف مركز', 'مشرفا مراكز', 'مشرفي مراكز', 'مشرف مركز'),
              countAr((centers ?? []).length, 'مركز', 'مركزان', 'مراكز', 'مركزاً'),
            ].join(' · ')}
          </p>
        </div>
        {canCreate && template === 'figma' ? <Link href="/staff/new" className={primaryLink}>إضافة معلم أو موظف</Link> : null}
      </div>
      <StaffTabs current="list" showTitles={showTitles} showArchive={me.global_roles.includes('admin')} />
      {canCreate && template !== 'figma' ? <div className="mb-5"><StaffCreateForm centers={creatable} roles={['teacher', 'staff']} allowNoCenter={staffScope === 'all'} /></div> : null}
      <StaffDirectory
        rows={rows}
        centers={(centers ?? []) as { id: string; name: string }[]}
        titles={titles}
        initial={filtersFromParams(sp)}
        meId={me.profile.id}
        canReset={can(me, 'staff.reset_password')}
        assignCenters={assignCenters}
        assignable={(assignable ?? []).map((c): AssignableCircle => ({ id: c.id, name: circleLabel(c.name, c.group_note), type: c.type, center_id: c.center_id, center: (c.centers as unknown as { name: string } | null)?.name ?? '' }))}
      />
    </div>
  );
}
