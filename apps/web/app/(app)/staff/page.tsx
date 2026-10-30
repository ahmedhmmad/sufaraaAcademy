import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { StaffCreateForm } from '@/components/StaffCreateForm';
import { Badge, btnGhost, Card, Empty, inputCls, PageHeader, Table, td } from '@/components/ui';
import { ROLE_LABELS_AR } from '@/lib/gate';
import { can, centersWith } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { getTemplate } from '@/lib/server/template';
import { FigmaStaff, type FigmaStaffRow } from './FigmaStaff';

export default async function StaffPage({ searchParams }: { searchParams: Promise<{ center?: string; role?: string; q?: string }> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();

  const [{ data: members }, { data: centers }, { data: globals }] = await checkedAll([
    supabase
      .from('center_memberships')
      .select('id, user_id, role, centers(id, name), profiles(full_name, username, email, active)')
      .eq('active', true)
      .order('role'),
    supabase.from('centers').select('id, name').eq('active', true).order('name'),
    supabase.from('user_global_roles').select('role, profiles(full_name, username, email)').order('role'),
  ]);

  const q = (sp.q ?? '').trim();
  const shown = (members ?? []).filter((m) => {
    const p = m.profiles as unknown as { full_name: string; username: string | null } | null;
    const c = m.centers as unknown as { id: string } | null;
    return (!sp.center || c?.id === sp.center) && (!sp.role || m.role === sp.role) && (!q || (p?.full_name ?? '').includes(q) || (p?.username ?? '').includes(q));
  });
  const countOf = (role: string) => (members ?? []).filter((m) => m.role === role).length;

  // المراكز التي يجوز الإنشاء فيها والأدوار المسموحة (للعرض: الفرض في القاعدة)
  const staffScope = centersWith(me, 'users.create_staff');
  const supScope = centersWith(me, 'centers.assign_supervisor');
  const creatable = (centers ?? []).filter((c) => staffScope === 'all' || staffScope.includes(c.id) || supScope === 'all' || supScope.includes(c.id));
  const roles: ('teacher' | 'center_supervisor' | 'staff')[] = [];
  if (can(me, 'users.create_staff')) roles.push('teacher', 'staff');
  if (can(me, 'centers.assign_supervisor')) roles.push('center_supervisor');

  // قالب Figma (D72): نفس البيانات بتصميم القالب
  if ((await getTemplate()) === 'figma') {
    const rows: FigmaStaffRow[] = shown.map((m) => {
      const p = m.profiles as unknown as { full_name: string; username: string | null; active: boolean };
      const c = m.centers as unknown as { id: string; name: string } | null;
      return { membershipId: m.id, userId: m.user_id, name: p.full_name, login: p.username, role: m.role, center: c?.name ?? '—', centerId: c?.id ?? null, active: p.active };
    });
    const gl = (globals ?? []).map((g) => {
      const p = g.profiles as unknown as { full_name: string; username: string | null } | null;
      return { name: p?.full_name ?? '—', login: p?.username ?? null, role: g.role };
    });
    return (
      <FigmaStaff
        rows={rows}
        globals={gl}
        centers={centers ?? []}
        filters={{ q, center: sp.center ?? '', role: sp.role ?? '' }}
        counts={{ teachers: countOf('teacher'), supervisors: countOf('center_supervisor'), staff: countOf('staff'), globals: gl.length }}
        createForm={
          roles.length && creatable.length ? (
            <Link href="/staff/new" className="gold-button inline-flex">
              إضافة عضو طاقم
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
