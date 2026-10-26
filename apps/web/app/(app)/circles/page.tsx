import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { Badge, Card, Empty, inputCls, btnGhost, PageHeader, Table, td } from '@/components/ui';
import { can, centersWith } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { CircleCreateForm } from './CircleCreateForm';

const GENDER_AR: Record<string, string> = { mixed: 'مختلطة', m: 'ذكور', f: 'إناث' };

export default async function CirclesPage({ searchParams }: { searchParams: Promise<{ center?: string; type?: string }> }) {
  const { center, type } = await searchParams;
  const { supabase, me } = await requireSession();

  let q = supabase.from('circles').select('id, name, type, gender, capacity, active, center_id, centers(name)').order('name');
  if (center) q = q.eq('center_id', center);
  if (type === 'hifz' || type === 'course') q = q.eq('type', type);

  const [{ data: circles }, { data: centers }, { data: teachers }, { data: enrolled }] = await checkedAll([
    q,
    supabase.from('centers').select('id, name').order('name'),
    supabase.from('circle_teachers').select('circle_id, kind, profiles(full_name)').is('valid_to', null).eq('kind', 'main'),
    supabase.from('enrollments').select('circle_id').eq('status', 'active'),
  ]);

  const teacherOf = new Map<string, string>();
  for (const t of teachers ?? []) teacherOf.set(t.circle_id, (t.profiles as unknown as { full_name: string } | null)?.full_name ?? '—');
  const enrolledCount = new Map<string, number>();
  for (const e of enrolled ?? []) enrolledCount.set(e.circle_id, (enrolledCount.get(e.circle_id) ?? 0) + 1);

  const manage = centersWith(me, 'circles.manage');
  const creatable = (centers ?? []).filter((c) => manage === 'all' || manage.includes(c.id));

  return (
    <>
      <PageHeader
        title="الحلقات والدورات"
        subtitle="حلقات التحفيظ والدورات في مراكزك"
        actions={can(me, 'circles.manage') && creatable.length ? <CircleCreateForm centers={creatable} defaultCenterId={center} /> : undefined}
      />
      <Card>
        <form method="get" className="mb-4 flex flex-wrap items-end gap-2">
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
            <span className="mb-1 block text-slate-600">النوع</span>
            <select name="type" defaultValue={type ?? ''} className={`${inputCls} min-w-32`}>
              <option value="">الكل</option>
              <option value="hifz">تحفيظ</option>
              <option value="course">دورات</option>
            </select>
          </label>
          <button type="submit" className={btnGhost}>
            تصفية
          </button>
        </form>
        {circles?.length ? (
          <Table head={['الحلقة', 'المركز', 'النوع', 'الجنس', 'المعلم الرئيسي', 'المسجلون', 'الحالة']}>
            {circles.map((c) => (
              <tr key={c.id}>
                <td className={td}>
                  <Link href={`/circles/${c.id}`} className="font-medium text-navy underline-offset-2 hover:underline">
                    {c.name}
                  </Link>
                </td>
                <td className={td}>{(c.centers as unknown as { name: string } | null)?.name}</td>
                <td className={td}><Badge tone={c.type === 'hifz' ? 'gold' : 'navy'}>{c.type === 'hifz' ? 'تحفيظ' : 'دورة'}</Badge></td>
                <td className={td}>{GENDER_AR[c.gender]}</td>
                <td className={td}>{teacherOf.get(c.id) ?? <span className="text-slate-400">لم يُعيَّن</span>}</td>
                <td className={`${td} tabular-nums`}>
                  {enrolledCount.get(c.id) ?? 0}
                  {c.capacity ? <span className="text-slate-400"> / {c.capacity}</span> : null}
                </td>
                <td className={td}>{c.active ? <Badge tone="green">نشطة</Badge> : <Badge>موقوفة</Badge>}</td>
              </tr>
            ))}
          </Table>
        ) : (
          <Empty>لا حلقات مطابقة.</Empty>
        )}
      </Card>
    </>
  );
}
