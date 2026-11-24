import { notFound } from 'next/navigation';
import { ListHeader } from '@/components/ListKit';
import { can } from '@/lib/me';
import { checkedAll } from '@/lib/server/query';
import { getRoleTitles } from '@/lib/server/role-titles';
import { requireSession } from '@/lib/server/session';
import { StaffTabs } from '../StaffTabs';
import { CenterGroupsBoard, type CenterGroup } from './CenterGroupsBoard';
import { RoleTitlesBoard, TitlesDelegates, type RoleRow } from './RoleTitlesBoard';

const GLOBAL = ['admin', 'academy_director', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor', 'accountant'];
const CENTER = ['center_supervisor', 'teacher', 'staff'];

/**
 * المسمّيات والمناصب (D116): مسمّى كل دور قابل للتعديل (للمدير، أو لمن مُنح role_titles.manage)، وأصحاب كل منصب عام
 * مع تعيين شخص وإزالته (roles.assign_global، D111). أدوار المراكز تُعيَّن من صفحة المركز، وعددها هنا للاطلاع.
 */
export default async function RoleTitlesPage() {
  const { supabase, me } = await requireSession();
  const canTitles = can(me, 'role_titles.manage');
  const canAssign = can(me, 'roles.assign_global');
  const canGroups = can(me, 'centers.assign_supervisor');
  if (!canTitles && !canAssign && !canGroups) notFound();

  const RT = await getRoleTitles(supabase);
  const isAdmin = me.global_roles.includes('admin') || can(me, 'permissions.grant');
  const { data: delegates } = isAdmin ? await supabase.rpc('role_titles_delegates') : { data: [] };
  const [{ data: globals }, { data: members }, { data: staff }] = await checkedAll([
    supabase.from('user_global_roles').select('user_id, role, profiles(full_name)'),
    supabase.from('center_memberships').select('role, amir_group_id').eq('active', true),
    supabase.from('profiles').select('id, full_name').eq('account_kind', 'staff').eq('active', true).order('full_name').limit(1000),
  ]);
  const [{ data: groupRows }, { data: groupMembers }, { data: amirs }, { data: centerRows }] = canGroups
    ? await checkedAll([
        supabase.from('center_groups').select('id, name').order('name'),
        supabase.from('center_group_members').select('center_id, group_id'),
        supabase.from('center_group_amirs').select('group_id, user_id').eq('active', true),
        supabase.from('centers').select('id, name').eq('active', true).order('name'),
      ])
    : [{ data: [] }, { data: [] }, { data: [] }, { data: [] }];
  const groups: CenterGroup[] = (groupRows ?? []).map((g) => ({
    id: g.id as string,
    name: g.name as string,
    centers: (groupMembers ?? []).filter((m) => m.group_id === g.id).map((m) => m.center_id as string),
    amir: ((amirs ?? []).find((a) => a.group_id === g.id)?.user_id as string | undefined) ?? null,
  }));
  const rows: RoleRow[] = [
    ...GLOBAL.map((role) => ({
      role,
      title: RT[role] ?? role,
      global: true,
      holders: (globals ?? [])
        .filter((g) => g.role === role)
        .map((g) => ({ id: g.user_id as string, name: (g.profiles as unknown as { full_name: string } | null)?.full_name ?? '—' })),
      count: 0,
    })),
    ...CENTER.map((role) => ({ role, title: RT[role] ?? role, global: false, holders: [], count: (members ?? []).filter((m) => m.role === role && !m.amir_group_id).length })),
    { role: 'centers_amir', title: RT.centers_amir ?? 'أمير مراكز', global: false, holders: [], count: (amirs ?? []).length },
  ];

  return (
    <div className="space-y-5">
      <ListHeader title="المعلمون والطاقم" subtitle="مسمّيات المناصب وأصحابها: المسمّى يظهر في كل الشاشات والمطبوعات، والصلاحيات لا تتغير" />
      <StaffTabs current="titles" showTitles showArchive={me.global_roles.includes('admin')} />
      {isAdmin ? <TitlesDelegates delegates={(delegates as { id: string; name: string }[] | null) ?? []} staff={(staff ?? []).map((s) => ({ id: s.id as string, name: s.full_name as string }))} /> : null}
      <RoleTitlesBoard
        rows={rows}
        staff={(staff ?? []).map((s) => ({ id: s.id as string, name: s.full_name as string }))}
        canTitles={canTitles}
        canAssign={canAssign}
        selfId={me.profile.id}
      />
      {canGroups ? (
        <CenterGroupsBoard
          groups={groups}
          centers={(centerRows ?? []).map((c) => ({ id: c.id as string, name: c.name as string }))}
          staff={(staff ?? []).map((s) => ({ id: s.id as string, name: s.full_name as string }))}
          amirTitle={RT.centers_amir ?? 'أمير مراكز'}
        />
      ) : null}
    </div>
  );
}
