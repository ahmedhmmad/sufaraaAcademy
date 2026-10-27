import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { StaffCreateForm } from '@/components/StaffCreateForm';
import { Badge, Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { ROLE_LABELS_AR } from '@/lib/gate';
import { can, centersWith } from '@/lib/me';
import { requireSession } from '@/lib/server/session';

export default async function StaffPage() {
  const { supabase, me } = await requireSession();

  const [{ data: members }, { data: centers }, { data: globals }] = await checkedAll([
    supabase
      .from('center_memberships')
      .select('id, role, centers(id, name), profiles(full_name, username, email)')
      .eq('active', true)
      .order('role'),
    supabase.from('centers').select('id, name').eq('active', true).order('name'),
    supabase.from('user_global_roles').select('role, profiles(full_name, username, email)').order('role'),
  ]);

  // المراكز التي يجوز الإنشاء فيها والأدوار المسموحة (للعرض: الفرض في القاعدة)
  const staffScope = centersWith(me, 'users.create_staff');
  const supScope = centersWith(me, 'centers.assign_supervisor');
  const creatable = (centers ?? []).filter((c) => staffScope === 'all' || staffScope.includes(c.id) || supScope === 'all' || supScope.includes(c.id));
  const roles: ('teacher' | 'center_supervisor' | 'staff')[] = [];
  if (can(me, 'users.create_staff')) roles.push('teacher', 'staff');
  if (can(me, 'centers.assign_supervisor')) roles.push('center_supervisor');

  return (
    <>
      <PageHeader
        title="الطاقم"
        subtitle="المعلمون ومشرفو المراكز والموظفون. لا بريد يُرسل: كلمة المرور المؤقتة تُسلَّم يدوياً"
      />
      {roles.length && creatable.length ? <div className="mb-5"><StaffCreateForm centers={creatable} roles={roles} /></div> : null}
      <div className="space-y-5">
        {globals?.length ? (
          <Card title="أدوار الأكاديمية العامة">
            <Table head={['الاسم', 'الدخول', 'الدور']}>
              {globals.map((g, i) => {
                const p = g.profiles as unknown as { full_name: string; username: string | null; email: string | null } | null;
                return (
                  <tr key={`${p?.full_name}-${g.role}-${i}`}>
                    <td className={td}>{p?.full_name ?? '—'}</td>
                    <td className={td} dir="ltr"><span className="font-mono text-xs">{p?.username ?? p?.email ?? '—'}</span></td>
                    <td className={td}><Badge tone="navy">{ROLE_LABELS_AR[g.role] ?? g.role}</Badge></td>
                  </tr>
                );
              })}
            </Table>
          </Card>
        ) : null}

        <Card title="طاقم المراكز">
          {members?.length ? (
            <Table head={['الاسم', 'الدخول', 'الدور', 'المركز']}>
              {members.map((m) => {
                const p = m.profiles as unknown as { full_name: string; username: string | null; email: string | null } | null;
                const c = m.centers as unknown as { id: string; name: string } | null;
                return (
                  <tr key={m.id}>
                    <td className={td}>{p?.full_name ?? '—'}</td>
                    <td className={td} dir="ltr"><span className="font-mono text-xs">{p?.username ?? p?.email ?? '—'}</span></td>
                    <td className={td}><Badge tone={m.role === 'center_supervisor' ? 'gold' : 'gray'}>{ROLE_LABELS_AR[m.role] ?? m.role}</Badge></td>
                    <td className={td}>
                      {c ? (
                        <Link href={`/centers/${c.id}`} className="text-navy hover:underline">
                          {c.name}
                        </Link>
                      ) : (
                        '—'
                      )}
                    </td>
                  </tr>
                );
              })}
            </Table>
          ) : (
            <Empty>لا طاقم ظاهر لك بعد.</Empty>
          )}
        </Card>
      </div>
    </>
  );
}
