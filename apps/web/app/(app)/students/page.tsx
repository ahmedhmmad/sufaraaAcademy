import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { Badge, btnGhost, Card, Empty, inputCls, PageHeader, Table, td } from '@/components/ui';
import { can, centersWith } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { STUDENT_STATUS as STATUS_AR } from '@/lib/labels';
import { StudentCreateForm } from './StudentCreateForm';
import { getTemplate } from '@/lib/server/template';
import { FigmaStudents, type FigmaStudentRow } from './FigmaStudents';


export default async function StudentsPage({ searchParams }: { searchParams: Promise<{ center?: string; status?: string; q?: string }> }) {
  const { center, status, q: search } = await searchParams;
  const { supabase, me } = await requireSession();

  let q = supabase
    .from('students')
    .select('id, status, home_center_id, centers(name), profiles!students_profile_id_fkey!inner(full_name, username, gender)')
    .order('created_at', { ascending: false })
    .limit(200);
  if (center) q = q.eq('home_center_id', center);
  if (status && STATUS_AR[status]) q = q.eq('status', status);
  if (search?.trim()) q = q.ilike('profiles.full_name', `%${search.trim().replace(/[%_]/g, '')}%`);

  const [{ data: students }, { data: centers }, { data: enrollments }] = await checkedAll([
    q,
    supabase.from('centers').select('id, name').order('name'),
    supabase.from('enrollments').select('student_id, circles(name)').eq('status', 'active'),
  ]);

  const circlesOf = new Map<string, string[]>();
  for (const e of enrollments ?? []) {
    const name = (e.circles as unknown as { name: string } | null)?.name;
    if (name) circlesOf.set(e.student_id, [...(circlesOf.get(e.student_id) ?? []), name]);
  }

  const creatable = centersWith(me, 'users.create_student');
  const createCenters = (centers ?? []).filter((c) => creatable === 'all' || creatable.includes(c.id));
  const canCreate = can(me, 'users.create_student') && createCenters.length > 0;

  // قالب Figma (D72): نفس البيانات بتصميم القالب
  if ((await getTemplate()) === 'figma') {
    const ids = (students ?? []).map((s) => s.id);
    const { data: prog } = ids.length ? await supabase.from('student_progress').select('student_id, total_new_quarters').in('student_id', ids) : { data: [] as { student_id: string; total_new_quarters: number }[] };
    const quartersOf = new Map((prog ?? []).map((p) => [p.student_id, p.total_new_quarters]));
    const rows: FigmaStudentRow[] = (students ?? []).map((s) => {
      const pr = s.profiles as unknown as { full_name: string; username: string | null };
      return {
        id: s.id,
        name: pr.full_name,
        login: pr.username,
        center: (s.centers as unknown as { name: string } | null)?.name ?? '—',
        circles: circlesOf.get(s.id) ?? [],
        status: s.status,
        quarters: quartersOf.get(s.id) ?? 0,
      };
    });
    return (
      <FigmaStudents
        rows={rows}
        centers={centers ?? []}
        filters={{ q: search ?? '', center: center ?? '', status: status ?? '' }}
        createForm={
          canCreate ? (
            <Link href="/students/new" className="gold-button inline-flex">
              إضافة طالب
            </Link>
          ) : null
        }
      />
    );
  }

  return (
    <>
      <PageHeader
        title="الطلاب"
        subtitle="الطلاب في مراكزك. يدخل الطالب باسم المستخدم، وكلمته المؤقتة تُسلَّم يدوياً"
      />
      {can(me, 'users.create_student') && createCenters.length ? <div className="mb-5"><StudentCreateForm centers={createCenters} defaultCenterId={center} /></div> : null}
      <Card>
        <form method="get" className="mb-4 flex flex-wrap items-end gap-2">
          <label className="text-sm">
            <span className="mb-1 block text-slate-600">بحث بالاسم</span>
            <input name="q" defaultValue={search ?? ''} className={`${inputCls} min-w-44`} placeholder="جزء من الاسم" />
          </label>
          <label className="text-sm">
            <span className="mb-1 block text-slate-600">المركز</span>
            <select name="center" defaultValue={center ?? ''} className={`${inputCls} min-w-40`}>
              <option value="">كل المراكز</option>
              {centers?.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </label>
          <label className="text-sm">
            <span className="mb-1 block text-slate-600">الحالة</span>
            <select name="status" defaultValue={status ?? ''} className={`${inputCls} min-w-32`}>
              <option value="">الكل</option>
              {Object.entries(STATUS_AR).map(([k, v]) => (
                <option key={k} value={k}>
                  {v.label}
                </option>
              ))}
            </select>
          </label>
          <button type="submit" className={btnGhost}>
            تصفية
          </button>
        </form>

        {students?.length ? (
          <Table head={['الطالب', 'اسم الدخول', 'المركز', 'الحلقات', 'الحالة']}>
            {students.map((s) => {
              const p = s.profiles as unknown as { full_name: string; username: string | null };
              const st = STATUS_AR[s.status]!;
              return (
                <tr key={s.id}>
                  <td className={td}>
                    <Link href={`/students/${s.id}`} className="font-medium text-navy underline-offset-2 hover:underline">
                      {p.full_name}
                    </Link>
                  </td>
                  <td className={td} dir="ltr"><span className="font-mono text-xs">{p.username}</span></td>
                  <td className={td}>{(s.centers as unknown as { name: string } | null)?.name}</td>
                  <td className={td}>
                    {circlesOf.get(s.id)?.map((n) => (
                      <Badge key={n} tone="gray">
                        {n}
                      </Badge>
                    )) ?? <span className="text-slate-400">غير مسجَّل</span>}
                  </td>
                  <td className={td}><Badge tone={st.tone}>{st.label}</Badge></td>
                </tr>
              );
            })}
          </Table>
        ) : (
          <Empty>لا طلاب مطابقون.</Empty>
        )}
      </Card>
    </>
  );
}
