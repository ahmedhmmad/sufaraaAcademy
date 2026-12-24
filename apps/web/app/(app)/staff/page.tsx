import { TeacherKindTags } from '@/components/CircleKind';
import { KIND_FILTERS, matchesKindFilter } from '@/lib/teaching-kind-filter';
import type { TeachingKind } from '@/lib/server/teaching-kinds';
import { circleName } from '@/lib/circle-label';
import { checkedAll } from '@/lib/server/query';
import { arabicIncludes } from '@/lib/arabic';
import Link from 'next/link';
import { StaffCreateForm } from '@/components/StaffCreateForm';
import { Badge, btnGhost, Card, Empty, inputCls, PageHeader, Table, td } from '@/components/ui';
import { getRoleTitles } from '@/lib/server/role-titles';
import { StaffTabs } from './StaffTabs';
import { can, centersWith } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { getTemplate } from '@/lib/server/template';
import { Kpi } from '@/components/PageKit';
import { cell, DataTable, field, FilterBar, ListHeader, primaryLink } from '@/components/ListKit';
import { ResetPasswordButton } from '@/components/ResetPasswordButton';
import { distinctPeople, groupByPerson } from '@/lib/staff-people';

export default async function StaffPage({ searchParams }: { searchParams: Promise<{ center?: string; role?: string; q?: string; status?: string; idle?: string; kind?: string }> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  const RT = await getRoleTitles(supabase);
  const showTitles = can(me, 'role_titles.manage') || can(me, 'roles.assign_global') || can(me, 'centers.assign_supervisor');

  const [{ data: members }, { data: centers }, { data: globals }] = await checkedAll([
    supabase
      .from('center_memberships')
      .select('id, user_id, role, centers(id, name), profiles(full_name, username, email, phone, active)')
      .eq('active', true)
      .order('role'),
    supabase.from('centers').select('id, name').eq('active', true).order('name'),
    supabase.from('user_global_roles').select('user_id, role, profiles(full_name, username, email)').order('role'),
  ]);

  const { data: staffAll } = await supabase.from('profiles').select('id, full_name, username, email, active').eq('account_kind', 'staff').is('archived_at', null).limit(5000);
  const { data: globalIds } = await supabase.from('user_global_roles').select('user_id');
  const assigned = new Set([...(members ?? []).map((m) => m.user_id as string), ...(globalIds ?? []).map((g) => g.user_id as string)]);
  const unassigned = (staffAll ?? []).filter((p) => !assigned.has(p.id as string));
  const unassignedBox = unassigned.length ? (
    <div className="mb-5 rounded-2xl border border-gold bg-gold-soft p-4">
      <p className="mb-2 text-sm font-bold text-navy">موظفون بلا مركز ولا منصب ({unassigned.length}): افتح صفحة الموظف لتمنحه منصباً عاماً أو عضوية مركز</p>
      <div className="flex flex-wrap gap-2">
        {unassigned.map((p) => (
          <Link key={p.id as string} href={`/staff/${p.id as string}`} className="rounded-full border border-line bg-white px-3 py-1 text-sm font-bold text-navy hover:border-gold">
            {p.full_name as string}{p.active ? '' : ' (معطَّل)'}
          </Link>
        ))}
      </div>
    </div>
  ) : null;

  const q = (sp.q ?? '').trim();
  // صفة كل معلم (spec/125) بنداء واحد؛ تعذّر القراءة يُظهر القائمة بلا شارات
  const teacherIds = [...new Set((members ?? []).filter((m) => m.role === 'teacher').map((m) => m.user_id as string))];
  const { data: kindRows } = teacherIds.length ? await supabase.rpc('teaching_kinds_list', { p_users: teacherIds }) : { data: null };
  const kindsOf = (kindRows ?? {}) as Record<string, TeachingKind[]>;
  const shown = (members ?? []).filter((m) => {
    const p = m.profiles as unknown as { full_name: string; username: string | null; active: boolean } | null;
    const c = m.centers as unknown as { id: string } | null;
    return (!sp.center || c?.id === sp.center) && (!sp.role || m.role === sp.role) && (!sp.status || (sp.status === 'active') === (p?.active ?? false)) && (!q || arabicIncludes(p?.full_name, q) || (p?.username ?? '').includes(q)) && matchesKindFilter(kindsOf[m.user_id as string], sp.kind);
  });
  // العدّ بالأشخاص لا بالعضويات: من له أكثر من مركز يُعدّ مرة واحدة (D272)
  const countOf = (role: string) => distinctPeople((members ?? []).filter((m) => m.role === role));
  const centerOf = (m: { centers: unknown }) => m.centers as unknown as { id: string; name: string } | null;

  // المراكز التي يجوز الإنشاء فيها والأدوار المسموحة (للعرض: الفرض في القاعدة)
  const staffScope = centersWith(me, 'users.create_staff');
  const supScope = centersWith(me, 'centers.assign_supervisor');
  const creatable = (centers ?? []).filter((c) => staffScope === 'all' || staffScope.includes(c.id) || supScope === 'all' || supScope.includes(c.id));
  const roles: ('teacher' | 'center_supervisor' | 'staff')[] = [];
  if (can(me, 'users.create_staff')) roles.push('teacher', 'staff');
  // مشرف المركز يُعيَّن من بطاقته في صفحة المركز (D101: مشرف واحد يحلّ الجديد محل السابق)، لا من إنشاء الحساب

  // قائمة الطاقم (إعادة هيكلة بطلب المالك، spec/32): مؤشرات تقود إلى إجراء، وتصفية، وجدول بحلقات كل عضو وطلابه وإجراءات مفيدة
  if ((await getTemplate()) === 'figma') {
    const userIds = [...new Set((members ?? []).map((m) => m.user_id))];
    const { data: teaching } = userIds.length
      ? await supabase.from('circle_teachers').select('user_id, circle_id, circles(name, group_note)').in('user_id', userIds).is('valid_to', null)
      : { data: [] as { user_id: string; circle_id: string; circles: unknown }[] };
    const circleIds = [...new Set((teaching ?? []).map((t) => t.circle_id))];
    const { data: enr } = circleIds.length
      ? await supabase.from('enrollments').select('circle_id').in('circle_id', circleIds).eq('status', 'active')
      : { data: [] as { circle_id: string }[] };
    const studentsIn = new Map<string, number>();
    for (const e of enr ?? []) studentsIn.set(e.circle_id, (studentsIn.get(e.circle_id) ?? 0) + 1);
    const circlesOf = new Map<string, { id: string; name: string }[]>();
    for (const t of teaching ?? []) circlesOf.set(t.user_id, [...(circlesOf.get(t.user_id) ?? []), { id: t.circle_id, name: circleName(t.circles) }]);
    const teachers = (members ?? []).filter((m) => m.role === 'teacher');
    const idle = teachers.filter((m) => !circlesOf.get(m.user_id)?.length);
    const idleCount = distinctPeople(idle);
    const disabledCount = distinctPeople((members ?? []).filter((m) => !(m.profiles as unknown as { active: boolean } | null)?.active));
    const list = groupByPerson(sp.idle === '1' ? shown.filter((m) => m.role === 'teacher' && !circlesOf.get(m.user_id)?.length) : shown, centerOf);
    const canReset = can(me, 'staff.reset_password');

    return (
      <div className="space-y-6">
        <ListHeader
          title="المعلمون والطاقم"
          subtitle="من يعمل في مراكزك، وحلقات كل معلم وعدد طلابه"
          action={roles.length && creatable.length ? <Link href="/staff/new" className={primaryLink}>إضافة معلم أو موظف</Link> : null}
        />
        <StaffTabs current="list" showTitles={showTitles} showArchive={me.global_roles.includes('admin')} />
        {unassignedBox}
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
          <Kpi label="المعلمون" value={distinctPeople(teachers)} unit="معلم" hint={`في ${new Set(teachers.map((m) => (m.centers as unknown as { id: string } | null)?.id)).size} من المراكز`} icon="staff" accent="navy" />
          <Link href={`/staff?idle=1${sp.center ? `&center=${sp.center}` : ''}`} className="block h-full">
            <Kpi label="معلمون بلا حلقة" value={idleCount} hint={idleCount ? 'اضغط لعرضهم وإسنادهم' : 'كل المعلمين لهم حلقات'} icon="alert" accent="gold" />
          </Link>
          <Kpi label="مشرفو المراكز" value={countOf('center_supervisor')} hint={`والموظفون ${countOf('staff')}`} icon="structure" accent="green" />
          <Kpi label="حسابات معطَّلة" value={disabledCount} hint="لا تستطيع الدخول حتى تُفعَّل" icon="shield" accent="info" />
        </div>
        <FilterBar action="/staff" clearHref="/staff">
          <input name="q" defaultValue={q} placeholder="بحث بالاسم أو اسم الدخول" className={`${field} min-w-52`} />
          <select name="center" defaultValue={sp.center ?? ''} className={`${field} min-w-40`}>
            <option value="">كل المراكز</option>
            {centers?.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
          </select>
          <select name="role" defaultValue={sp.role ?? ''} className={`${field} min-w-36`}>
            <option value="">كل الأدوار</option>
            {(['teacher', 'center_supervisor', 'staff'] as const).map((r) => <option key={r} value={r}>{RT[r]}</option>)}
          </select>
          <select name="kind" defaultValue={sp.kind ?? ''} aria-label="صفة المعلم" className={`${field} min-w-40`}>
            <option value="">كل الصفات</option>
            {KIND_FILTERS.map(([k, label]) => <option key={k} value={k}>{label}</option>)}
          </select>
          <select name="status" defaultValue={sp.status ?? ''} className={`${field} min-w-32`}>
            <option value="">كل الحسابات</option>
            <option value="active">مفعَّلة</option>
            <option value="inactive">معطَّلة</option>
          </select>
        </FilterBar>
        {sp.idle === '1' ? (
          <p className="text-sm font-bold text-gold-700">
            تعرض المعلمين بلا حلقة · <Link href="/staff" className="underline">عرض الكل</Link>
          </p>
        ) : null}
        {list.length ? (
          <DataTable head={['م', 'الاسم', 'الدور', 'المركز', 'الحلقات', 'الطلاب', 'الجوال', 'الإجراءات']} minWidth="56rem">
            {list.map((person, i) => {
              const m = person.items[0]!;
              const p = (m.profiles as unknown as { full_name: string; username: string | null; email: string | null; phone: string | null; active: boolean } | null) ?? { full_name: '—', username: null, email: null, phone: null, active: true };
              const mine = circlesOf.get(m.user_id) ?? [];
              const login = p.username ?? p.email ?? '';
              return (
                <tr key={m.user_id} className="hover:bg-paper">
                  <td className={`${cell} w-12 tabular-nums text-ink-muted`}>{i + 1}</td>
                  <td className={cell}>
                    <Link href={`/staff/${m.user_id}`} className="font-bold text-navy hover:underline">{p.full_name}</Link>
                    {!p.active ? <span className="ms-2"><Badge tone="red">معطَّل</Badge></span> : null}
                  </td>
                  <td className={cell}>
                    <div className="flex flex-wrap gap-1">
                      {person.roles.map((r) => <Badge key={r} tone={r === 'center_supervisor' ? 'gold' : r === 'teacher' ? 'navy' : 'gray'}>{RT[r] ?? r}</Badge>)}
                      <TeacherKindTags kinds={kindsOf[m.user_id]} />
                    </div>
                  </td>
                  <td className={cell}>
                    {person.centers.length ? person.centers.map((c, k) => (
                      <span key={c.id}>{k ? '، ' : ''}<Link href={`/centers/${c.id}`} className="hover:underline">{c.name}</Link></span>
                    )) : '—'}
                  </td>
                  <td className={cell}>
                    {mine.length ? (
                      mine.map((x, i) => (
                        <span key={x.id}>
                          {i ? '، ' : ''}
                          <Link href={`/circles/${x.id}`} className="hover:underline">{x.name}</Link>
                        </span>
                      ))
                    ) : person.roles.includes('teacher') ? (
                      <span className="font-bold text-gold-700">بلا حلقة</span>
                    ) : (
                      '—'
                    )}
                  </td>
                  <td className={`${cell} tabular-nums`}>{mine.reduce((n, x) => n + (studentsIn.get(x.id) ?? 0), 0) || '—'}</td>
                  <td className={cell}><span dir="ltr" className="tabular-nums text-ink-muted">{p.phone ? p.phone.replace(/^\+/, '00') : '—'}</span></td>
                  <td className={cell}>
                    <div className="flex flex-wrap items-center gap-2">
                      {canReset && login && m.user_id !== me.profile.id ? <ResetPasswordButton userId={m.user_id} login={login} /> : null}
                      {person.roles.includes('teacher') && !mine.length ? <Link href={`/staff/${m.user_id}?tab=circles`} className="text-xs font-bold text-gold-700 hover:underline">إسناد حلقة</Link> : null}
                    </div>
                  </td>
                </tr>
              );
            })}
          </DataTable>
        ) : (
          <Empty>لا أحد مطابق.</Empty>
        )}
        {globals?.length ? (
          <section className="space-y-3">
            <div>
              <h2 className="text-lg font-extrabold text-navy">إدارة الأكاديمية</h2>
              <p className="text-sm text-ink-muted">أصحاب الأدوار العامة على مستوى الأكاديمية كلها</p>
            </div>
            <DataTable head={['م', 'الاسم', 'الدور', 'اسم الدخول', 'الإجراءات']} minWidth="38rem">
              {globals.map((g, i) => {
                const gp = g.profiles as unknown as { full_name: string; username: string | null; email: string | null } | null;
                return (
                  <tr key={`${g.role}-${i}`} className="hover:bg-paper">
                    <td className={`${cell} w-12 tabular-nums text-ink-muted`}>{i + 1}</td>
                    <td className={`${cell} font-bold text-navy`}><Link href={`/staff/${g.user_id}`} className="hover:underline">{gp?.full_name ?? '—'}</Link></td>
                    <td className={cell}><Badge tone="navy">{RT[g.role] ?? g.role}</Badge></td>
                    <td className={cell}><span dir="ltr" className="font-mono text-xs text-ink-muted">{gp?.username ?? gp?.email ?? '—'}</span></td>
                    <td className={cell}>
                      {canReset && (gp?.username ?? gp?.email) && g.user_id !== me.profile.id ? <ResetPasswordButton userId={g.user_id} login={(gp?.username ?? gp?.email) as string} /> : null}
                      {me.global_roles.includes('admin') && g.user_id !== me.profile.id ? <Link href={`/staff/${g.user_id}`} className="ms-3 text-xs font-bold text-gold-700 hover:underline">حذف / إدارة الحساب</Link> : null}
                    </td>
                  </tr>
                );
              })}
            </DataTable>
          </section>
        ) : null}
      </div>
    );
  }

  return (
    <>
      <PageHeader
        title="الطاقم"
        subtitle="المعلمون ومشرفو المراكز والموظفون. لا بريد يُرسل: كلمة المرور المؤقتة تُسلَّم يدوياً"
      />
      <StaffTabs current="list" showTitles={showTitles} showArchive={me.global_roles.includes('admin')} />
      {unassignedBox}
      {roles.length && creatable.length ? <div className="mb-5"><StaffCreateForm centers={creatable} roles={roles} allowNoCenter={staffScope === 'all'} /></div> : null}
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
                    <td className={td}><Link href={`/staff/${g.user_id}`} className="font-bold text-navy hover:underline">{p?.full_name ?? '—'}</Link></td>
                    <td className={td} dir="ltr"><span className="font-mono text-xs">{p?.username ?? p?.email ?? '—'}</span></td>
                    <td className={td}><Badge tone="navy">{RT[g.role] ?? g.role}</Badge></td>
                  </tr>
                );
              })}
            </Table>
          </Card>
        ) : null}

        <Card title="طاقم المراكز">
          <form method="get" className="mb-4 flex flex-wrap items-end gap-2">
            <label className="text-sm">
              <span className="mb-1 block text-ink-muted">بحث بالاسم</span>
              <input name="q" defaultValue={q} placeholder="اسم أو اسم دخول" className={`${inputCls} min-w-44`} />
            </label>
            <label className="text-sm">
              <span className="mb-1 block text-ink-muted">المركز</span>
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
              <span className="mb-1 block text-ink-muted">الدور</span>
              <select name="role" defaultValue={sp.role ?? ''} className={`${inputCls} min-w-36`}>
                <option value="">كل الأدوار</option>
                {['teacher', 'center_supervisor', 'staff'].map((r) => (
                  <option key={r} value={r}>
                    {RT[r]}
                  </option>
                ))}
              </select>
            </label>
            <label className="text-sm">
              <span className="mb-1 block text-ink-muted">صفة المعلم</span>
              <select name="kind" defaultValue={sp.kind ?? ''} className={`${inputCls} min-w-40`}>
                <option value="">كل الصفات</option>
                {KIND_FILTERS.map(([k, label]) => <option key={k} value={k}>{label}</option>)}
              </select>
            </label>
            <button type="submit" className={btnGhost}>
              تصفية
            </button>
          </form>
          {shown.length ? (
            <Table head={['الاسم', 'الدخول', 'الدور', 'المركز']}>
              {groupByPerson(shown, centerOf).map((person) => {
                const m = person.items[0]!;
                const p = m.profiles as unknown as { full_name: string; username: string | null; email: string | null; active: boolean } | null;
                return (
                  <tr key={m.user_id}>
                    <td className={td}>
                      <Link href={`/staff/${m.user_id}`} className="font-bold text-primary-container hover:underline">
                        {p?.full_name ?? '—'}
                      </Link>
                      {p && !p.active ? <span className="ms-2"><Badge tone="red">معطَّل</Badge></span> : null}
                    </td>
                    <td className={td} dir="ltr"><span className="font-mono text-xs">{p?.username ?? p?.email ?? '—'}</span></td>
                    <td className={td}>
                      <div className="flex flex-wrap gap-1">
                        {person.roles.map((r) => <Badge key={r} tone={r === 'center_supervisor' ? 'gold' : 'gray'}>{RT[r] ?? r}</Badge>)}
                        <TeacherKindTags kinds={kindsOf[m.user_id]} />
                      </div>
                    </td>
                    <td className={td}>
                      {person.centers.length ? person.centers.map((c, k) => (
                        <span key={c.id}>{k ? '، ' : ''}<Link href={`/centers/${c.id}`} className="text-navy hover:underline">{c.name}</Link></span>
                      )) : '—'}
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
