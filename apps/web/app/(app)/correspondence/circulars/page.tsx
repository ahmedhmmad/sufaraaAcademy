import { notFound } from 'next/navigation';
import { requireSession } from '@/lib/server/session';
import { DocumentsView } from '../Documents';

export default async function CircularsPage({ searchParams }: { searchParams: Promise<{ s?: string; y?: string; q?: string; t?: string }> }) {
  const { me } = await requireSession();
  if (!me.global_roles.length && !me.memberships.length) notFound();
  return (
    <DocumentsView
      basePath="/correspondence/circulars"
      title="التعاميم والخطط"
      subtitle="التعاميم الصادرة عن الإدارة وخطط العمل، بالأرشفة نفسها: يرفعها المخوَّلون ويطّلع عليها الجمهور المحدَّد"
      categories={[
        { value: 'circular', label: 'تعميم' },
        { value: 'plan', label: 'خطة' },
      ]}
      sp={await searchParams}
    />
  );
}
