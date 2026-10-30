import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { StaffCreateForm } from '@/components/StaffCreateForm';
import { Badge, btnGhost, Card, Empty, inputCls, PageHeader, Table, td } from '@/components/ui';
import { ROLE_LABELS_AR } from '@/lib/gate';
import { can, centersWith } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { getTemplate } from '@/lib/server/template';
import { FigmaStaff, type FigmaStaffRow } from './FigmaStaff';

export default async function StaffPage({ searchParams }: { searchParams: Promise<{ center?: string; role?: string; q?: string; status?: string }> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();

  const [{ data: members }, { data: centers }, { data: globals }] = await checkedAll([
    supabase
      .from('center_memberships')
      .select('id, user_id, role, centers(id, name), profiles(full_name, username, email, phone, active)')
      .eq('active', true)
      .order('role'),
    supabase.from('centers').select('id, name').eq('active', true).order('name'),
    supabase.from('user_global_roles').select('role, profiles(full_name, username, email)').order('role'),
  ]);

  const q = (sp.q ?? '').trim();
  const shown = (members ?? []).filter((m) => {
    const p = m.profiles as unknown as { full_name: string; username: string | null; active: boolean } | null;
    const c = m.centers as unknown as { id: string } | null;
    return (!sp.center || c?.id === sp.center) && (!sp.role || m.role === sp.role) && (!sp.status || (sp.status === 'active') === (p?.active ?? false)) && (!q || (p?.full_name ?? '').includes(q) || (p?.username ?? '').includes(q));
  });
  const countOf = (role: string) => (members ?? []).filter((m) => m.role === role).length;

  // المراكز التي يجوز الإنشاء فيها والأدوار المسموحة (للعرض: الفرض في القاعدة)
  const staffScope = centersWith(me, 'users.create_staff');
  const supScope = centersWith(me, 'centers.assign_supervisor');
  const creatable = (centers ?? []).filter((c) => staffScope === 'all' || staffScope.includes(c.id) || supScope === 'all' || supScope.includes(c.id));
  const roles: ('teacher' | 'center_supervisor' | 'staff')[] = [];
  if (can(me, 'users.create_staff')) roles.push('teacher', 'staff');
  if (can(me, 'centers.assign_supervisor')) roles.push('center_supervisor');

  // قالب Figma: قائمة الطاقم بالتصميم المرجعي (المعلمون والطاقم، مع الحلقات والطلاب لكل عضو)
  if ((await getTemplate()) === 'figma') {
    const userIds = [...new Set((members ?? []).map((m) => m.user_id))];
    const { data: teaching } = userIds.length
      ? await supabase.from('circle_teachers').select('user_id, circle_id').in('user_id', userIds).is('valid_to', null)
      : { data: [] as { user_id: string; circle_id: string }[] };
    const circleIds = [...new Set((teaching ?? []).map((t) => t.circle_id))];
    const { data: active } = circleIds.length
      ? await supabase.from('enrollments').select('circle_id').in('circle_id', circleIds).eq('status', 'active')
      : { data: [] as { circle_id: string }[] };
    const studentsIn = new Map<string, number>();
    for (const e of active ?? []) studentsIn.set(e.circle_id, (studentsIn.get(e.circle_id) ?? 0) + 1);
    const circlesOf = new Map<string, string[]>();
    for (const t of teaching ?? []) circlesOf.set(t.user_id, [...(circlesOf.get(t.user_id) ?? []), t.circle_id]);

    const rows: FigmaStaffRow[] = shown.map((m) => {
      const p = m.profiles as unknown as { full_name: string; phone: string | null; active: boolean };
      const c = m.centers as unknown as { id: string; name: string } | null;
      const mine = circlesOf.get(m.user_id) ?? [];
      const students = mine.reduce((n, id) => n + (studentsIn.get(id) ?? 0), 0);
      return {
        membershipId: m.id,
        userId: m.user_id,
        name: p.full_name,
        phone: p.phone,
        role: m.role,
        center: c?.name ?? '—',
        circleCount: mine.length,
        studentCount: students,
        active: p.active,
      };
    });
    const withCircles = new Set((teaching ?? []).map((t) => t.user_id)).size;
    const everyone = (members ?? []).map((m) => (m.profiles as unknown as { active: boolean }).active);
    return (
      <FigmaStaff
        rows={rows}
        centers={centers ?? []}
        filters={{ q, center: sp.center ?? '', role: sp.role ?? '', status: sp.status ?? '' }}
        counts={{
          total: everyone.length,
          active: everyone.filter(Boolean).length,
          inactive: everyone.filter((a) => !a).length,
          withCircles,
        }}
        exportHref={null}
        createForm={
          roles.length && creatable.length ? (
            <Link href="/staff/new" className="gold-button inline-flex">
              إضافة معلم أو موظف
            </Link>
          ) : null
        }
      />
    );
  }

  return (
    <>
      <PageHeader
        title="الطاقم"
        subtitle="المعلمون ومشرفو المراكز والموظفون. لا بريد يُرسل: كلمة المرور المؤقتة تُسلَّم يدوياً"
      />
      {roles.length && creatable.length ? <div className="mb-5"><StaffCreateForm centers={creatable} roles={roles} /></div> : null}
      <div className="mb-5 grid grid-cols-2 gap-4 lg:grid-cols-4">
        {[
          ['المعلمون', countOf('teacher')],
          ['مشرفو المراكز', countOf('center_supervisor')],
          ['الموظفون', countOf('staff')],
          ['أدوار الأكاديمية العامة', globals?.length ?? 0],
        ].map(([label, n]) => (
          <div key={label as string} className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <div className="text-sm font-bold text-ink-muted">{label}</div>
            <div className="mt-1 text-3xl font-extrabold tabular-nums text-primary-container">{n}</div>
          </div>
        ))}
      </div>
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
          <form method="get" className="mb-4 flex flex-wrap items-end gap-2">
            <label className="text-sm">
              <span className="mb-1 block text-slate-600">بحث بالاسم</span>
              <input name="q" defaultValue={q} placeholder="اسم أو اسم دخول" className={`${inputCls} min-w-44`} />
            </label>
            <label className="text-sm">
              <span className="mb-1 block text-slate-600">المركز</span>
              <select name="center" defaultValue={sp.center ?? ''} className={`${inputCls} min-w-40`}>
                <option value="">كل المراكز</option>
                {(centers ?? []).map((c) => (
                  <option key={c.id} value={c.id}>
                    {c.name}
                  </option>
                ))}
              </select>
            </label>
            <label className="text-sm">
              <span className="mb-1 block text-slate-600">الدور</span>
              <select name="role" defaultValue={sp.role ?? ''} className={`${inputCls} min-w-36`}>
                <option value="">كل الأدوار</option>
                {['teacher', 'center_supervisor', 'staff'].map((r) => (
                  <option key={r} value={r}>
                    {ROLE_LABELS_AR[r]}
                  </option>
                ))}
              </select>
            </label>
            <button type="submit" className={btnGhost}>
              تصفية
            </button>
          </form>
          {shown.length ? (
            <Table head={['الاسم', 'الدخول', 'الدور', 'المركز']}>
              {shown.map((m) => {
                const p = m.profiles as unknown as { full_name: string; username: string | null; email: string | null; active: boolean } | null;
                const c = m.centers as unknown as { id: string; name: string } | null;
                return (
                  <tr key={m.id}>
                    <td className={td}>
                      <Link href={`/staff/${m.user_id}`} className="font-bold text-primary-container hover:underline">
                        {p?.full_name ?? '—'}
                      </Link>
                      {p && !p.active ? <span className="ms-2"><Badge tone="red">معطَّل</Badge></span> : null}
                    </td>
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
            <Empty>{members?.length ? 'لا نتائج مطابقة للتصفية.' : 'لا طاقم ظاهر لك بعد.'}</Empty>
          )}
        </Card>
      </div>
    </>
  );
}
