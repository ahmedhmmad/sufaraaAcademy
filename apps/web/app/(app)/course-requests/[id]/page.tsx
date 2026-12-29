import Link from 'next/link';
import { notFound } from 'next/navigation';
import { KindTag } from '@/components/CircleKind';
import { Badge, btnGhost, btnPrimary, Card, PageHeader } from '@/components/ui';
import { REQUEST_STATUS, timeRange, type CourseRequest } from '@/lib/course-request';
import { DELIVERY_MODE, WEEKDAY_AR } from '@/lib/labels';
import { UUID_RE } from '@/lib/uuid';
import { requireSession } from '@/lib/server/session';
import { Decision } from './Decision';

const ACTION: Record<string, string> = { approve: 'اعتمد', reject: 'رفض', return: 'أعاد للتعديل' };
const GENDER_AR: Record<string, string> = { m: 'ذكور', f: 'إناث', mixed: 'مختلطة' };

export default async function CourseRequestPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();
  const { data, error } = await supabase.rpc('get_course_request', { p_id: id });
  if (error || !data) notFound();
  const r = data as CourseRequest;
  const mine = r.teacher_id === me.profile.id;
  const rows: [string, string][] = [
    ['المركز', r.center],
    ['المعلم', r.teacher],
    ['الدورة', r.program],
    ['عدد الطلاب', String(r.expected_students)],
    ['البداية', r.start_date],
    ['النهاية', r.end_date],
    ['الأيام', r.weekdays.map((d) => WEEKDAY_AR[d]).join('، ')],
    ['الوقت', timeRange(r.start_time, r.end_time)],
    ['الجنس', GENDER_AR[r.gender] ?? r.gender],
    ['طريقة الانعقاد', DELIVERY_MODE[r.delivery_mode]?.label ?? r.delivery_mode],
    ['المكان', r.location ?? '—'],
    ...(r.meeting_link ? ([['رابط اللقاء', r.meeting_link]] as [string, string][]) : []),
  ];
  return (
    <>
      <PageHeader title={r.name} subtitle="طلب دورة جديدة" actions={<Badge tone={REQUEST_STATUS[r.status].tone}>{REQUEST_STATUS[r.status].label}</Badge>} />
      <div className="space-y-4">
        <Card>
          <div className="mb-3"><KindTag type="course" /></div>
          <dl className="grid gap-3 sm:grid-cols-2">
            {rows.map(([label, value]) => (
              <div key={label}>
                <dt className="text-sm text-gold-700">{label} :</dt>
                <dd className="break-words font-bold text-navy">{value}</dd>
              </div>
            ))}
          </dl>
        </Card>
        {r.status === 'pending' && r.workflow?.step_name ? <p className="text-sm text-ink-muted">الطلب الآن عند: {r.workflow.step_name}</p> : null}
        {r.status === 'approved' && r.circle_id ? (
          <div className="flex flex-wrap gap-3">
            {/* D297: الخطوة التالية للمعلم من الطلب نفسه */}
            {mine ? <Link href={`/students/new?circle=${r.circle_id}`} className={btnPrimary}>إضافة طلاب الدورة</Link> : null}
            <Link href={`/courses/${r.circle_id}`} className={mine ? btnGhost : btnPrimary}>صفحة الدورة</Link>
          </div>
        ) : null}
        <Decision
          requestId={r.id}
          workflow={r.status === 'pending' && r.workflow?.can_act ? { id: r.workflow.id, step: r.workflow.step_no, version: r.workflow.version } : null}
          canEdit={mine && r.status === 'returned'}
          canCancel={mine && (r.status === 'pending' || r.status === 'returned')}
        />
        {r.workflow?.actions.length ? (
          <Card title="سجل القرارات">
            <ul className="divide-y divide-line">
              {r.workflow.actions.map((a) => (
                <li key={a.at} className="py-2 text-sm">
                  <span className="font-bold text-navy">{a.actor}</span> {ACTION[a.action] ?? a.action}
                  <span className="text-ink-muted"> · {new Date(a.at).toLocaleDateString('ar-EG', { day: 'numeric', month: 'long' })}</span>
                  {a.comment ? <p className="text-ink">{a.comment}</p> : null}
                </li>
              ))}
            </ul>
          </Card>
        ) : null}
      </div>
    </>
  );
}
