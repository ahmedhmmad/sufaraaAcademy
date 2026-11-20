import { Badge, Card, Empty, PageHeader } from '@/components/ui';
import { Reason } from './Reason';
import { requireSession } from '@/lib/server/session';
import { RejectionActions } from './RejectionActions';

export interface Rejection {
  id: string;
  op_type: string;
  payload: Record<string, unknown>;
  work_date: string | null;
  error_code: string;
  error_details: Record<string, unknown>;
  created_at: string;
  status: 'open' | 'resubmitted' | 'dismissed';
  handled_at: string | null;
  handled_note: string | null;
  handler: string | null;
  version: number;
  sender: { id: string; name: string } | null;
  center: { id: string; name: string } | null;
  circle: { id: string; name: string; type: string } | null;
  can_review: boolean;
}

const OP_AR: Record<string, string> = {
  'teacher_attendance.record': 'إقرار المعلم بحضوره',
  'student_attendance.record': 'حضور الطلاب',
  'work.create': 'رصد عمل',
  'work.update': 'تعديل عمل',
  'work.void': 'إلغاء عمل',
  'exam_scores.submit': 'رصد درجات اختبار',
};
const STATUS: Record<Rejection['status'], { label: string; tone: 'gold' | 'green' | 'gray' }> = {
  open: { label: 'بانتظار القرار', tone: 'gold' },
  resubmitted: { label: 'أُعيد تقديمه', tone: 'green' },
  dismissed: { label: 'أُغلق', tone: 'gray' },
};
const TABS = [
  ['open', 'بانتظار القرار'],
  ['resubmitted', 'أُعيد تقديمها'],
  ['dismissed', 'المغلقة'],
] as const;

const day = (d: string) => new Date(`${d}T12:00:00Z`).toLocaleDateString('ar-EG', { weekday: 'long', day: 'numeric', month: 'long', timeZone: 'UTC' });

function summary(r: Rejection): string {
  const p = r.payload;
  const items = Array.isArray(p.p_items) ? p.p_items.length : 0;
  switch (r.op_type) {
    case 'student_attendance.record':
      return `${items} ${items === 1 ? 'طالب' : 'طلاب'}`;
    case 'work.create':
      return `${typeof p.p_kind === 'string' ? p.p_kind : ''} · ${Number(p.p_quarters ?? 0) / 4} صفحة`;
    case 'exam_scores.submit':
      return `${items} ${items === 1 ? 'مختبَر' : 'مختبَرين'}`;
    default:
      return '';
  }
}

/** spec/53 (D11، BR-2.14): عمليات تطبيق المعلم التي رفضها الخادم عند المزامنة. المرسل يراها، ومشرف مركزها يعيدها باسمه أو يغلقها بسبب. */
export default async function SyncRejectionsPage({ searchParams }: { searchParams: Promise<{ status?: string }> }) {
  const sp = await searchParams;
  const status = TABS.some(([k]) => k === sp.status) ? sp.status! : 'open';
  const { supabase } = await requireSession();
  const { data, error } = await supabase.rpc('list_sync_rejections', { p_status: status });
  if (error) throw new Error(error.message);
  const list = (data ?? []) as Rejection[];

  return (
    <>
      <PageHeader
        title="عمليات التطبيق المرفوضة"
        subtitle="ما سجّله المعلم في التطبيق دون اتصال ورفضه الخادم عند الإرسال (يوم مغلق، أو خارج النافذة، أو حلقة لم تعد له). لا يضيع شيء: أعِد تقديمه باسمك بعد المراجعة، أو أغلقه بسبب."
      />
      <nav className="mb-4 flex flex-wrap gap-2" aria-label="حالة المرفوضات">
        {TABS.map(([k, l]) => (
          <a
            key={k}
            href={`/sync-rejections?status=${k}`}
            aria-current={k === status ? 'page' : undefined}
            className={`inline-flex h-9 items-center rounded-xl px-4 text-sm font-bold ${k === status ? 'bg-navy text-white' : 'border border-line bg-white text-navy hover:bg-navy-50'}`}
          >
            {l}
          </a>
        ))}
      </nav>
      {list.length ? (
        <div className="space-y-4">
          {list.map((r) => (
            <Card key={r.id}>
              <div className="flex flex-wrap items-start justify-between gap-3">
                <div className="min-w-0 space-y-1">
                  <div className="flex flex-wrap items-center gap-2">
                    <Badge tone={STATUS[r.status].tone}>{STATUS[r.status].label}</Badge>
                    <span className="font-bold text-navy">{OP_AR[r.op_type] ?? r.op_type}</span>
                    {summary(r) ? <span className="text-sm text-ink-muted">{summary(r)}</span> : null}
                  </div>
                  <p className="text-sm text-ink">
                    <span className="font-bold text-gold-700">المعلم: </span>
                    {r.sender?.name ?? '-'}
                    {r.circle ? (
                      <>
                        <span className="font-bold text-gold-700"> · الحلقة: </span>
                        {r.circle.name}
                      </>
                    ) : null}
                    {r.center ? <span className="text-ink-muted"> · {r.center.name}</span> : null}
                  </p>
                  <p className="text-sm text-ink">
                    {r.work_date ? (
                      <>
                        <span className="font-bold text-gold-700">يوم العمل: </span>
                        {day(r.work_date)} ·{' '}
                      </>
                    ) : null}
                    <span className="text-ink-muted">وصل {new Date(r.created_at).toLocaleString('ar-EG', { day: 'numeric', month: 'long', hour: '2-digit', minute: '2-digit' })}</span>
                  </p>
                  <Reason code={r.error_code} details={r.error_details} />
                  {r.status !== 'open' ? (
                    <p className="text-sm text-ink-muted">
                      {r.status === 'resubmitted' ? 'أعاده' : 'أغلقه'} {r.handler ?? ''}
                      {r.handled_note ? ` · ${r.handled_note}` : ''}
                    </p>
                  ) : null}
                </div>
                {r.status === 'open' && r.can_review ? <RejectionActions id={r.id} version={r.version} resubmittable={r.op_type !== 'teacher_attendance.record'} /> : null}
              </div>
            </Card>
          ))}
        </div>
      ) : (
        <Empty>لا عمليات في هذه القائمة.</Empty>
      )}
    </>
  );
}
