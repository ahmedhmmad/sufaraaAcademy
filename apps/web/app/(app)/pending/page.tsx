import Link from 'next/link';
import { Badge, Card, Empty, PageHeader } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import { getPendingActions } from '@/lib/server/pending-actions';

interface Item {
  kind: string;
  type: string;
  title: string;
  detail: string;
  link: string;
  since: string;
}

const KIND: Record<string, { label: string; tone: 'navy' | 'gold' | 'info' | 'green' | 'amber' }> = {
  approval: { label: 'اعتماد', tone: 'navy' },
  exam: { label: 'اختبار', tone: 'info' },
  certificate: { label: 'شهادة', tone: 'gold' },
  expense: { label: 'مصروف', tone: 'amber' },
  reward: { label: 'مكافأة', tone: 'amber' },
  monthly_report: { label: 'تقرير شهري', tone: 'green' },
  transfer: { label: 'طلب نقل', tone: 'gold' },
  activity: { label: 'فعالية', tone: 'info' },
};

/** spec/32 ب-1 (D98): كل ما ينتظر قرارك في مكان واحد. القرار نفسه في صفحة كل بند بفحوصها المعتادة. */
export default async function PendingPage() {
  const { supabase } = await requireSession();
  const { data, error } = await getPendingActions(supabase);
  // لا يُعرض «لا شيء ينتظرك» عند فشل القراءة
  if (error) throw new Error(error.message);
  const items = (data ?? []) as Item[];
  const groups = Object.keys(KIND)
    .map((k) => ({ k, list: items.filter((i) => i.kind === k) }))
    .filter((g) => g.list.length);

  return (
    <>
      <PageHeader title="بانتظار إجرائي" subtitle="الاعتمادات والموافقات التي تنتظرك، الأقدم أولاً. افتح البند لاتخاذ القرار." />
      {groups.length ? (
        <div className="space-y-6">
          {groups.map(({ k, list }) => (
            <Card key={k} title={`${KIND[k]!.label} (${list.length})`}>
              <ul className="divide-y divide-line">
                {list.map((i, n) => (
                  <li key={`${i.link}-${n}`} className="flex flex-wrap items-center justify-between gap-3 py-3">
                    <div className="min-w-0">
                      <div className="flex items-center gap-2">
                        <Badge tone={KIND[k]!.tone}>{KIND[k]!.label}</Badge>
                        <span className="truncate font-bold text-navy">{i.title}</span>
                      </div>
                      <p className="mt-1 text-sm text-ink-muted">
                        {i.detail} · منذ {new Date(i.since).toLocaleDateString('ar-EG', { day: 'numeric', month: 'long' })}
                      </p>
                    </div>
                    <Link href={i.link} className="inline-flex h-10 items-center rounded-xl bg-navy px-4 text-sm font-bold text-white hover:bg-navy-900">
                      افتح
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
