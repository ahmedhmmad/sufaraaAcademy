import Link from 'next/link';
import { KindTag, kindStripe } from '@/components/CircleKind';
import { Empty, PageHeader } from '@/components/ui';
import { circleHref } from '@/lib/circle-href';
import { can } from '@/lib/me';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { ArchiveCircle } from '../[id]/ArchiveCircle';
import { BulkCheck, BulkDeleteBar, BulkSelectProvider } from '../BulkCircleSelect';

/** أرشيف الحلقات والدورات (D121): ما أُرشف بطلابه وتقدمه، مع الاستعادة لمن يدير حلقات مركزها */
export default async function CirclesArchivePage() {
  const { supabase, me } = await requireSession();
  const [{ data: circles }, { data: teachers }, { data: enrolled }] = await checkedAll([
    supabase.from('circles').select('id, name, type, center_id, archived_at, start_date, centers(name)').not('archived_at', 'is', null).is('deleted_at', null).order('archived_at', { ascending: false }),
    supabase.from('circle_teachers').select('circle_id, profiles(full_name)').is('valid_to', null).eq('kind', 'main'),
    supabase.from('enrollments').select('circle_id').eq('status', 'active'),
  ]);
  const teacherOf = new Map<string, string>();
  for (const t of teachers ?? []) teacherOf.set(t.circle_id as string, (t.profiles as unknown as { full_name: string } | null)?.full_name ?? '—');
  const count = new Map<string, number>();
  for (const e of enrolled ?? []) count.set(e.circle_id as string, (count.get(e.circle_id as string) ?? 0) + 1);

  const isAdmin = me.global_roles.includes('admin');
  const bulkItems = isAdmin ? (circles ?? []).map((c) => ({ id: c.id as string, name: c.name as string, students: count.get(c.id as string) ?? 0 })) : [];

  return (
    <div className="space-y-5">
      <PageHeader title="أرشيف الحلقات والدورات" subtitle="لا تظهر في القوائم والكشوف والتقارير، وطلابها وتقدمهم محفوظون؛ والاستعادة تعيدها كما كانت" />
      <div className="flex flex-wrap gap-4">
        <Link href="/circles" className="text-sm font-bold text-gold-700 hover:underline">← الحلقات والدورات</Link>
        {me.global_roles.includes('admin') ? (
          <Link href="/circles/deleted" className="text-sm font-bold text-gold-700 hover:underline">المحذوفات (مدير النظام)</Link>
        ) : null}
      </div>
      {!circles?.length ? <Empty>لا حلقات ولا دورات في الأرشيف.</Empty> : (
        <BulkSelectProvider items={bulkItems}>
        <BulkDeleteBar />
        <div className="space-y-3">
          {circles.map((c) => (
            <div key={c.id as string} className={`flex flex-wrap items-center gap-3 rounded-2xl border border-line bg-white p-4 shadow-card ${kindStripe(c.type as string)}`}>
              <BulkCheck id={c.id as string} name={c.name as string} />
              <div className="min-w-0 flex-1">
                <Link href={circleHref({ id: c.id as string, type: c.type as string })} className="font-bold text-navy hover:underline">{c.name as string}</Link>
                <div className="text-xs text-ink-muted">
                  {(c.centers as unknown as { name: string } | null)?.name ?? '—'} · {teacherOf.get(c.id as string) ?? 'بلا معلم'} · {count.get(c.id as string) ?? 0} طالباً
                  {' '}· أُرشفت {(c.archived_at as string).slice(0, 10)}
                </div>
              </div>
              <KindTag type={c.type as string} />
              {can(me, 'circles.manage', c.center_id as string) ? <ArchiveCircle circleId={c.id as string} name={c.name as string} isCourse={c.type === 'course'} archived /> : null}
            </div>
          ))}
        </div>
        </BulkSelectProvider>
      )}
    </div>
  );
}
