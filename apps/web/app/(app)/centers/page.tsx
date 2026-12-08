import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { Badge, Empty } from '@/components/ui';
import { ListHeader } from '@/components/ListKit';
import { Kpi } from '@/components/PageKit';
import { countryName } from '@/lib/countries';
import { can } from '@/lib/me';
import { formatQuarters } from '@/lib/quarters';
import { requireSession } from '@/lib/server/session';
import { CenterCreateForm } from './CenterCreateForm';

interface Overview {
  id: string;
  new_quarters: number;
  att_total: number;
  att_present: number;
}

/** قائمة المراكز (إعادة هيكلة بطلب المالك، spec/32): مؤشرات تقود إلى إجراء، وبطاقة لكل مركز بأرقامه وتقدّمه هذا الشهر. */
export default async function CentersPage() {
  const { supabase, me } = await requireSession();

  const [[{ data: centers }, { data: circles }, { data: students }, { data: members }], { data: ov }] = await Promise.all([
    checkedAll([
    supabase.from('centers').select('id, name, code, country_code, currency, active, is_online').order('name'),
    supabase.from('circles').select('id, type, center_id').eq('active', true),
    supabase.from('students').select('home_center_id').eq('status', 'active'),
    supabase.from('center_memberships').select('center_id, role, amir_group_id, profiles(full_name)').eq('active', true),
    ]),
    supabase.rpc('center_overview'),
  ]);
  const monthOf = new Map((((ov as { centers?: Overview[] } | null)?.centers) ?? []).map((r) => [r.id, r]));

  const count = <T,>(rows: T[] | null, key: (r: T) => string) => {
    const m = new Map<string, number>();
    for (const r of rows ?? []) m.set(key(r), (m.get(key(r)) ?? 0) + 1);
    return m;
  };
  const studentsOf = count(students, (s) => s.home_center_id as string);
  const hifzOf = count((circles ?? []).filter((c) => c.type === 'hifz'), (c) => c.center_id as string);
  const coursesOf = count((circles ?? []).filter((c) => c.type === 'course'), (c) => c.center_id as string);
  const staffOf = count(members, (m) => m.center_id as string);
  const supervisorOf = new Map<string, string[]>();
  for (const m of members ?? []) {
    if (m.role !== 'center_supervisor' || m.amir_group_id) continue;
    const n = (m.profiles as unknown as { full_name: string } | null)?.full_name;
    if (n) supervisorOf.set(m.center_id as string, [...(supervisorOf.get(m.center_id as string) ?? []), n]);
  }

  const list = centers ?? [];
  const active = list.filter((c) => c.active);
  const noSupervisor = active.filter((c) => !supervisorOf.get(c.id)?.length);
  const month = new Date().toLocaleDateString('ar-EG', { month: 'long' });

  return (
    <div className="space-y-6">
      <ListHeader title="مراكز الأكاديمية" subtitle="كل مركز معزول عن غيره، وفيه حلقات التحفيظ والدورات وطاقمه" />

      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <Kpi label="المراكز النشطة" value={active.length} unit={list.length > active.length ? `من ${list.length}` : 'مركز'} icon="structure" accent="navy" />
        <Kpi label="الطلاب النشطون" value={(students ?? []).length} unit="طالب" hint="في كل المراكز" icon="students" accent="green" />
        <Kpi label="الحلقات والدورات" value={(circles ?? []).length} hint={`${(circles ?? []).filter((c) => c.type === 'hifz').length} تحفيظ · ${(circles ?? []).filter((c) => c.type === 'course').length} دورة`} icon="book" accent="gold" />
        <Kpi label="مراكز بلا مشرف" value={noSupervisor.length} hint={noSupervisor.length ? noSupervisor.map((c) => c.name).join('، ') : 'لكل مركز مشرف'} icon="alert" accent="info" />
      </div>

      {can(me, 'centers.manage') ? (
        <details className="rounded-2xl border border-line bg-white p-4 shadow-card">
          <summary className="cursor-pointer text-sm font-bold text-navy">إضافة مركز جديد</summary>
          <div className="mt-3">
            <CenterCreateForm />
          </div>
        </details>
      ) : null}

      {list.length ? (
        <ul className="grid gap-4 md:grid-cols-2 xl:grid-cols-3">
          {list.map((c) => {
            const o = monthOf.get(c.id);
            const att = o && o.att_total ? Math.round((o.att_present / o.att_total) * 100) : null;
            const sup = supervisorOf.get(c.id) ?? [];
            return (
              <li key={c.id}>
                <Link href={`/centers/${c.id}`} className="group block h-full rounded-2xl border border-line bg-white p-5 shadow-card transition hover:border-gold hover:shadow-hover">
                  <div className="flex items-start justify-between gap-2">
                    <div className="min-w-0">
                      <h2 className="truncate text-lg font-extrabold text-navy group-hover:underline">{c.name}</h2>
                      <p className="text-xs text-ink-muted">{countryName(c.country_code)} · {c.currency}</p>
                    </div>
                    <div className="flex shrink-0 flex-col items-end gap-1">
                      {c.is_online ? <Badge tone="gold">أونلاين</Badge> : null}
                      {c.active ? null : <Badge tone="red">موقوف</Badge>}
                    </div>
                  </div>
                  <p className="mt-2 text-sm">
                    <span className="font-bold text-gold-700">المشرف : </span>
                    {sup.length ? <span className="font-bold text-navy">{sup.join('، ')}</span> : <span className="font-bold text-gold-700">لم يُعيَّن</span>}
                  </p>
                  <div className="mt-3 grid grid-cols-4 gap-2 text-center">
                    {(
                      [
                        ['طالب', studentsOf.get(c.id) ?? 0],
                        ['حلقة', hifzOf.get(c.id) ?? 0],
                        ['دورة', coursesOf.get(c.id) ?? 0],
                        ['من الطاقم', staffOf.get(c.id) ?? 0],
                      ] as const
                    ).map(([l, v]) => (
                      <div key={l} className="rounded-xl bg-navy-50 py-2">
                        <div className="text-lg font-extrabold tabular-nums text-navy">{v}</div>
                        <div className="text-[11px] font-bold text-ink-muted">{l}</div>
                      </div>
                    ))}
                  </div>
                  <div className="mt-3 flex items-center justify-between rounded-xl bg-gold-soft px-3 py-2 text-xs">
                    <span className="font-bold text-ink-muted">{month}</span>
                    <span>
                      حفظ <b className="tabular-nums text-gold-700">{formatQuarters(o?.new_quarters ?? 0)}</b>
                    </span>
                    <span>
                      حضور <b className="tabular-nums text-navy">{att === null ? '—' : `${att}%`}</b>
                    </span>
                  </div>
                </Link>
              </li>
            );
          })}
        </ul>
      ) : (
        <Empty>لا مراكز ظاهرة لك بعد.</Empty>
      )}
    </div>
  );
}
