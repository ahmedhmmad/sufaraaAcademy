import { notFound } from 'next/navigation';
import { Empty, PageHeader } from '@/components/ui';
import { centersWith } from '@/lib/me';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { ProgramCard, ProgramCreate, type Program } from './ProgramForms';

/** كتالوج البرامج: حلقات التحفيظ والدورات العامة على مستوى الأكاديمية، والإدارة تسمح لكل مركز ببرامج معينة. */
export default async function ProgramsPage() {
  const { supabase, me } = await requireSession();
  if (centersWith(me, 'circles.manage') !== 'all') notFound();

  const [{ data: programs }, { data: centers }, { data: allowed }, { data: circles }] = await checkedAll([
    supabase.from('programs').select('*').order('name'),
    supabase.from('centers').select('id, name').eq('active', true).order('name'),
    supabase.from('center_programs').select('center_id, program_id'),
    supabase.from('circles').select('program_id').not('program_id', 'is', null),
  ]);
  const list = (programs ?? []) as Program[];
  const allowedOf = (id: string) => (allowed ?? []).filter((a) => a.program_id === id).map((a) => a.center_id as string);
  const circlesOf = (id: string) => (circles ?? []).filter((c) => c.program_id === id).length;
  const groups: [string, Program[]][] = [
    ['برامج حلقات التحفيظ', list.filter((p) => p.type === 'hifz')],
    ['برامج الدورات', list.filter((p) => p.type === 'course')],
  ];

  return (
    <>
      <PageHeader title="البرامج" subtitle="أنشئ حلقات التحفيظ والدورات هنا بشكل عام، ثم اسمح لكل مركز بتنفيذ ما يناسبه منها" actions={<ProgramCreate />} />
      <div className="mb-5 grid grid-cols-2 gap-4 lg:grid-cols-4">
        {[
          ['كل البرامج', list.length],
          ['برامج التحفيظ', list.filter((p) => p.type === 'hifz').length],
          ['برامج الدورات', list.filter((p) => p.type === 'course').length],
          ['الحلقات المنفَّذة منها', (circles ?? []).length],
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
                    <ProgramCard key={p.id} p={p} centers={centers ?? []} allowed={allowedOf(p.id)} circles={circlesOf(p.id)} />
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
