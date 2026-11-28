import { LearningHeading } from '@/components/learning/LearningWorkspace';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, Card, Empty } from '@/components/ui';
import { SetUp } from '@/components/UpTarget';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { OfferForm, type OfferRow } from './OfferForm';

export default async function ManageCatalogPage({ searchParams }: { searchParams: Promise<{ course?: string }> }) {
  const { supabase, me } = await requireSession();
  if (!can(me, 'settings.manage')) notFound();
  const { data, error } = await supabase.rpc('learning_catalog_admin');
  if (error) throw new Error('Unable to load the course catalogue editor');
  const offers = (data ?? []) as OfferRow[];
  const { course } = await searchParams;
  const selected = offers.find((item) => item.code === course) ?? offers[0];
  return (
    <div className="space-y-4">
      <SetUp href="/elrean" label="التعلّم الإلكتروني" />
      <LearningHeading title="إدارة كتالوج الدورات"
        actions={<Link href="/elrean/catalog" className="text-sm font-bold text-navy underline">عرض الكتالوج العام</Link>} />
      {!selected ? <Empty>لا توجد دورات مرمّزة ونشطة في سجل البرامج.</Empty> : (
        <div className="grid items-start gap-4 lg:grid-cols-[minmax(14rem,1fr)_minmax(0,3fr)]">
          <Card title="الدورات">
            <ul className="space-y-1">
              {offers.map((item) => (
                <li key={item.code}>
                  <Link href={`?course=${item.code}`} aria-current={selected.id === item.id ? 'page' : undefined}
                    className={`block rounded-lg px-3 py-2 text-sm text-navy hover:bg-navy-50 ${selected.id === item.id ? 'bg-navy-50 font-bold' : ''}`}>
                    <bdi className="me-2 text-ink-muted">{item.code}</bdi>{item.title}
                  </Link>
                </li>
              ))}
            </ul>
          </Card>
          <Card title={selected.title} action={<Badge tone={selected.published ? 'green' : 'gray'}>{selected.published ? selected.has_changes ? 'منشور وله مسوّدة' : 'منشور' : 'قيد الإعداد'}</Badge>}>
            <OfferForm key={selected.id} offer={selected} />
          </Card>
        </div>
      )}
    </div>
  );
}
