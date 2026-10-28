import { notFound } from 'next/navigation';
import { requireSession } from '@/lib/server/session';
import { DocumentsView } from '../Documents';

export default async function MinutesPage({ searchParams }: { searchParams: Promise<{ s?: string; y?: string; q?: string; t?: string }> }) {
  const { me } = await requireSession();
  if (!me.global_roles.length && !me.memberships.length) notFound();
  return (
    <DocumentsView
      basePath="/correspondence/minutes"
      title="محاضر الاجتماعات"
      subtitle="أرشيف محاضر الاجتماعات: يرفعها ويؤرشفها المدير والسكرتير العام، ويطّلع عليها من يخصّه الجمهور المحدَّد لكل محضر"
      categories={[{ value: 'minutes', label: 'محضر اجتماع' }]}
      sp={await searchParams}
    />
  );
}
