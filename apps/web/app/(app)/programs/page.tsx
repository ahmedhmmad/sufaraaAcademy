import { notFound } from 'next/navigation';
import { Empty, PageHeader } from '@/components/ui';
import { centersWith } from '@/lib/me';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { ProgramCard, ProgramCreate, type Program, type ProgramCircle } from './ProgramForms';

/** كتالوج البرامج: حلقات التحفيظ والدورات العامة على مستوى الأكاديمية، والإدارة تسمح لكل مركز ببرامج معينة. */
export default async function ProgramsPage() {
  const { supabase, me } = await requireSession();
  if (centersWith(me, 'circles.manage') !== 'all') notFound();

  const [{ data: programs }, { data: centers }, { data: allowed }, { data: circles }, { data: mains }, { data: tms }] = await checkedAll([
    supabase.from('programs').select('*').order('name'),
    supabase.from('centers').select('id, name').eq('active', true).order('name'),
    supabase.from('center_programs').select('center_id, program_id'),
    supabase.from('circles').select('id, name, type, center_id, program_id, centers(name)').order('name'),
    supabase.from('circle_teachers').select('circle_id, profiles(full_name)').is('valid_to', null).eq('kind', 'main'),
    supabase.from('center_memberships').select('user_id, center_id, profiles(full_name)').eq('role', 'teacher').eq('active', true),
  ]);
  const teacherOf = new Map<string, string>();
  for (const m of mains ?? []) teacherOf.set(m.circle_id, (m.profiles as unknown as { full_name: string } | null)?.full_name ?? '—');
  const teachersByCenter: Record<string, { id: string; name: string }[]> = {};
  for (const t of tms ?? []) (teachersByCenter[t.center_id] ??= []).push({ id: t.user_id, name: (t.profiles as unknown as { full_name: string } | null)?.full_name ?? '—' });
  const circlesOf = (id: string): ProgramCircle[] =>
    (circles ?? [])
      .filter((c) => c.program_id === id)
      .map((c) => ({ id: c.id, name: c.name, type: c.type, centerId: c.center_id, center: (c.centers as unknown as { name: string } | null)?.name ?? '', teacher: teacherOf.get(c.id) ?? null }));
  const list = (programs ?? []) as Program[];
  const allowedOf = (id: string) => (allowed ?? []).filter((a) => a.program_id === id).map((a) => a.center_id as string);
  const groups: [string, Program[]][] = [
    ['برامج حلقات التحفيظ', list.filter((p) => p.type === 'hifz')],
    ['برامج الدورات', list.filter((p) => p.type === 'course')],
  ];

  return (
    <>
      <PageHeader title="برامج الأكاديمية" subtitle="الحلقات والدورات على مستوى الأكاديمية: أنشئها هنا، وصنّفها (تحفيظ أو دورة)، واسمح لكل مركز بتنفيذ ما يناسبه، وأسند معلميها" />
      <div className="mb-5">
        <ProgramCreate />
      </div>
      <div className="mb-5 grid grid-cols-2 gap-4 lg:grid-cols-4">
        {[
          ['كل البرامج', list.length],
          ['برامج التحفيظ', list.filter((p) => p.type === 'hifz').length],
          ['برامج الدورات', list.filter((p) => p.type === 'course').length],
          ['كل الحلقات والدورات', (circles ?? []).length],
        ].map(([label, v]) => (
          <div key={label as string} className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <div className="text-sm font-bold text-ink-muted">{label}</div>
            <div className="mt-1 text-3xl font-extrabold tabular-nums text-primary-container">{v}</div>
          </div>
        ))}
      </div>

      {list.length ? (
        <div className="space-y-8">
          {groups.map(([title, items]) =>
            items.length ? (
              <section key={title}>
                <h2 className="mb-3 text-lg font-extrabold text-primary-container">{title}</h2>
                <div className="grid gap-4 xl:grid-cols-2">
                  {items.map((p) => (
                    <ProgramCard key={p.id} p={p} centers={centers ?? []} allowed={allowedOf(p.id)} circles={circlesOf(p.id)} teachersByCenter={teachersByCenter} />
                  ))}
                </div>
              </section>
            ) : null,
          )}
        </div>
      ) : (
        <Empty>لا برامج بعد. أنشئ أول برنامج (حلقة تحفيظ أو دورة) ثم اسمح به للمراكز.</Empty>
      )}
    </>
  );
}
