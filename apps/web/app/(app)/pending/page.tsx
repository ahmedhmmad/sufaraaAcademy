import Link from 'next/link';
import { Card, Empty, PageHeader } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import { getPendingTasks } from '@/lib/server/pending-actions';
import { pendingSections } from '@/lib/pending-groups';

/** spec/32 ب-1 (D98)، spec/137 (D306): كل سطر قرار واحد. القرار نفسه في صفحته بفحوصها المعتادة. */
export default async function PendingPage() {
  const { supabase } = await requireSession();
  const { tasks, error } = await getPendingTasks(supabase);
  // لا يُعرض «لا شيء ينتظرك» عند فشل القراءة
  if (error) throw new Error(error.message);

  return (
    <>
      <PageHeader title={tasks.length ? `بانتظار إجرائي (${tasks.length})` : 'بانتظار إجرائي'} subtitle="كل سطر قرار واحد ينتظرك، والأقدم أولاً." />
      {tasks.length ? (
        <div className="space-y-6">
          {pendingSections(tasks).map((s) => (
            <Card key={s.kind} title={`${s.label} (${s.list.length})`}>
              <ul className="divide-y divide-line">
                {s.list.map((t) => (
                  <li key={t.key} className="flex flex-wrap items-center justify-between gap-3 py-3">
                    <div className="min-w-0">
                      <b className="block truncate text-navy">{t.name}</b>
                      <p className="mt-1 text-sm text-ink-muted">
                        {t.detail} · منذ {new Date(t.since).toLocaleDateString('ar-EG', { day: 'numeric', month: 'long' })}
                      </p>
                    </div>
                    <Link href={t.link} className="inline-flex h-10 items-center rounded-xl bg-navy px-4 text-sm font-bold text-white hover:bg-navy-900">
                      {t.action}
                    </Link>
                  </li>
                ))}
              </ul>
            </Card>
          ))}
        </div>
      ) : (
        <Empty>لا شيء ينتظرك الآن.</Empty>
      )}
    </>
  );
}
