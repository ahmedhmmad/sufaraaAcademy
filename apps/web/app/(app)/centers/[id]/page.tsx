import { UUID_RE } from '@/lib/uuid';
import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { StaffCreateForm } from '@/components/StaffCreateForm';
import { Badge, Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { countryName } from '@/lib/countries';
import { ROLE_LABELS_AR } from '@/lib/gate';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { CircleTypeSwitch } from '../../circles/[id]/CircleTypeSwitch';
import { QuickAssign } from '../../circles/[id]/Members';
import { CenterEditForm } from './CenterEditForm';
import { MembershipEnd } from './MembershipEnd';

export default async function CenterPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();

  const { data: center } = await supabase.from('centers').select('*').eq('id', id).maybeSingle().throwOnError();
  if (!center) notFound();

  const [{ data: staff }, { data: circles }, { count: studentCount }] = await checkedAll([
    supabase
      .from('center_memberships')
      .select('id, user_id, role, profiles(full_name, username, email)')
      .eq('center_id', id)
      .eq('active', true)
      .order('role'),
    supabase.from('circles').select('id, name, type, active').eq('center_id', id).order('name'),
    supabase.from('students').select('id', { count: 'exact', head: true }).eq('home_center_id', id).eq('status', 'active'),
  ]);

  const { data: assigned } = await supabase.from('circle_teachers').select('circle_id').eq('kind', 'main').is('valid_to', null).in('circle_id', (circles ?? []).map((c) => c.id));
  const teacherIds = new Set((assigned ?? []).map((a) => a.circle_id as string));
  const staffRoles: ('teacher' | 'center_supervisor' | 'staff')[] = [];
  if (can(me, 'users.create_staff', id)) staffRoles.push('teacher', 'staff');
  if (can(me, 'centers.assign_supervisor', id)) staffRoles.push('center_supervisor');

  return (
    <>
      <PageHeader
        title={center.name}
        subtitle={`${countryName(center.country_code)} · ${center.currency} · ${studentCount ?? 0} طالباً نشطاً`}
        actions={
          <Link href="/centers" className="text-sm text-navy underline-offset-2 hover:underline">
            مراكز الأكاديمية
          </Link>
        }
      />
      <div className="space-y-5">
        <CenterEditForm
          center={center}
          canManage={can(me, 'centers.manage', id)}
          canSettings={can(me, 'center_settings.manage', id)}
        />

        <Card title="الطاقم">
          <div className="mb-3">
            {staffRoles.length ? <StaffCreateForm centers={[{ id, name: center.name }]} roles={staffRoles} defaultCenterId={id} /> : null}
          </div>
          {staff?.length ? (
            <Table head={['الاسم', 'الدخول', 'الدور', '']}>
              {staff.map((m) => {
                const p = m.profiles as unknown as { full_name: string; username: string | null; email: string | null } | null;
                return (
                  <tr key={m.id}>
                    <td className={td}>{p?.full_name ?? '—'}</td>
                    <td className={td} dir="ltr">
                      <span className="font-mono text-xs">{p?.username ?? p?.email ?? '—'}</span>
                    </td>
                    <td className={td}>
                      <Badge tone={m.role === 'center_supervisor' ? 'gold' : 'gray'}>{ROLE_LABELS_AR[m.role] ?? m.role}</Badge>
                    </td>
                    <td className={td}>
                      {can(me, m.role === 'center_supervisor' ? 'centers.assign_supervisor' : 'staff.manage', id) ? (
                        <MembershipEnd userId={m.user_id} centerId={id} role={m.role} />
                      ) : null}
                    </td>
                  </tr>
                );
              })}
            </Table>
          ) : (
            <Empty>لا طاقم في هذا المركز بعد.</Empty>
          )}
        </Card>

        {(['hifz', 'course'] as const).map((type) => {
          const rows = (circles ?? []).filter((c) => c.type === type);
          return (
            <Card key={type} title={type === 'hifz' ? 'حلقات التحفيظ' : 'حلقات الدورات'}>
              {rows.length ? (
                <ul className="divide-y divide-line-soft text-sm">
                  {rows.map((c) => (
                    <li key={c.id} className="flex flex-wrap items-center justify-between gap-2 py-2.5">
                      <Link href={`/circles/${c.id}`} className="font-bold text-primary-container hover:underline">
                        {c.name}
                      </Link>
                      <span className="flex items-center gap-2">
                        {c.active ? null : <Badge>موقوفة</Badge>}
                        <Link href={`/circles/${c.id}/day`} className="text-xs font-bold text-gold-600 hover:underline">
                          شاشة الحلقة
                        </Link>
                      </span>
                      {can(me, 'circles.manage', id) ? (
                        <div className="basis-full">
                          <div className="mb-2"><CircleTypeSwitch circleId={c.id} type={c.type} compact /></div>
                          <QuickAssign circleId={c.id} hasTeacher={teacherIds.has(c.id)} teachers={(staff ?? []).filter((m) => m.role === 'teacher').map((m) => ({ id: m.user_id as string, name: (m.profiles as unknown as { full_name: string } | null)?.full_name ?? '—' }))} />
                        </div>
                      ) : null}
                    </li>
                  ))}
                </ul>
              ) : (
                <Empty>{type === 'hifz' ? 'لا حلقات تحفيظ في هذا المركز بعد.' : 'لا دورات في هذا المركز بعد.'}</Empty>
              )}
            </Card>
          );
        })}
      </div>
    </>
  );
}
