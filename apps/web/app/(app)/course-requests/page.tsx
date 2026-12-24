import Link from 'next/link';
import { Badge, btnPrimary, Card, Empty, PageHeader } from '@/components/ui';
import { REQUEST_STATUS, type CourseRequest } from '@/lib/course-request';
import { requireSession } from '@/lib/server/session';

/** spec/125: «طلباتي» لمعلم الدورات بحالة كل طلب والخطوة التي هو عندها. */
export default async function CourseRequestsPage() {
  const { supabase } = await requireSession();
  const [mine, options] = await Promise.all([supabase.rpc('my_course_requests'), supabase.rpc('course_request_options')]);
  if (mine.error) throw mine.error;
  if (options.error) throw options.error;
  const list = (mine.data ?? []) as CourseRequest[];
  return (
    <>
      <PageHeader
        title="طلبات الدورات"
        subtitle="تُفتح الدورة بعد اعتماد مشرف المركز ثم مدير قسم الدورات"
        actions={((options.data ?? []) as unknown[]).length ? <Link href="/course-requests/new" className={btnPrimary}>إضافة دورة جديدة</Link> : undefined}
      />
      {list.length ? (
        <Card>
          <ul className="divide-y divide-line">
            {list.map((r) => (
              <li key={r.id} className="flex flex-wrap items-center justify-between gap-3 py-3">
                <div className="min-w-0">
                  <Link href={`/course-requests/${r.id}`} className="font-bold text-navy hover:underline">{r.name}</Link>
                  <p className="text-sm text-ink-muted">
                    {r.center}
                    {r.status === 'pending' && r.workflow?.step_name ? ` · عند ${r.workflow.step_name}` : ''}
                  </p>
                </div>
                <Badge tone={REQUEST_STATUS[r.status].tone}>{REQUEST_STATUS[r.status].label}</Badge>
              </li>
            ))}
          </ul>
        </Card>
      ) : (
        <Empty>لا طلبات بعد.</Empty>
      )}
    </>
  );
}
