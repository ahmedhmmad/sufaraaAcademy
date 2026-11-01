import { UUID_RE } from '@/lib/uuid';
import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { StaffCreateForm } from '@/components/StaffCreateForm';
import { Badge, Card, Empty, PageHeader, Table, td } from '@/components/ui';
import { countryName } from '@/lib/countries';
import { ROLE_LABELS_AR } from '@/lib/gate';
import { can, centersWith } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { CenterEditForm } from './CenterEditForm';
import { MembershipEnd } from './MembershipEnd';
import { FigmaCenterHero } from './FigmaCenterHero';
import { getTemplate } from '@/lib/server/template';

export default async function CenterPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();
  const catalog = centersWith(me, 'circles.manage') === 'all';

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

  const staffRoles: ('teacher' | 'center_supervisor' | 'staff')[] = [];
  if (can(me, 'users.create_staff', id)) staffRoles.push('teacher', 'staff');
  if (can(me, 'centers.assign_supervisor', id)) staffRoles.push('center_supervisor');

  const figma = (await getTemplate()) === 'figma';
  const hifzCount = (circles ?? []).filter((x) => x.type === 'hifz').length;
  const courseCount = (circles ?? []).filter((x) => x.type === 'course').length;

  return (
    <>
      {figma ? (
        <FigmaCenterHero
          name={center.name}
          country={countryName(center.country_code)}
          currency={center.currency}
          timezone={center.timezone}
          students={studentCount ?? 0}
          circles={hifzCount}
          courses={courseCount}
          staff={staff?.length ?? 0}
          backHref="/centers"
        />
      ) : (
        <PageHeader
          title={center.name}
          subtitle={`${countryName(center.country_code)} · ${center.currency} · ${studentCount ?? 0} طالباً نشطاً`}
          actions={
            <Link href="/centers" className="text-sm text-navy underline-offset-2 hover:underline">
              مراكز الأكاديمية
            </Link>
          }
        />
      )}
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

        <Card title="الحلقات والدورات">
          <p className="mb-3 text-sm text-ink-muted">
            {(circles ?? []).filter((x) => x.type === 'hifz').length} حلقة تحفيظ · {(circles ?? []).filter((x) => x.type === 'course').length} دورة.
            {catalog ? ' تُدار الحلقات والدورات وتصنيفها وإسناد معلميها من «برامج الأكاديمية».' : ''}
          </p>
          {/* كتالوج البرامج للأدوار العامة وحدها (D65)؛ ومشرف المركز يفتح حلقات مركزه */}
          <Link
            href={catalog ? '/programs' : `/circles?center=${id}`}
            className="inline-flex h-10 items-center rounded-xl border-[1.5px] border-primary-container px-4 text-sm font-bold text-primary-container hover:bg-navy-50"
          >
            {catalog ? 'فتح برامج الأكاديمية' : 'حلقات المركز ودوراته'}
          </Link>
        </Card>
      </div>
    </>
  );
}
