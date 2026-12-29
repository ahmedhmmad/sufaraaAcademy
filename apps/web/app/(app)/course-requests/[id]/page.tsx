import Link from 'next/link';
import { notFound } from 'next/navigation';
import { KindTag } from '@/components/CircleKind';
import { Badge, btnGhost, btnPrimary, Card, PageHeader } from '@/components/ui';
import { REQUEST_STATUS, timeRange, type CourseRequest } from '@/lib/course-request';
import { DELIVERY_MODE, WEEKDAY_AR } from '@/lib/labels';
import { UUID_RE } from '@/lib/uuid';
import { requireSession } from '@/lib/server/session';
import { Decision } from './Decision';

const ACTION: Record<string, { label: string; tone: 'green' | 'red' | 'gold' }> = {
  approve: { label: 'اعتماد', tone: 'green' },
  reject: { label: 'رفض', tone: 'red' },
  return: { label: 'إعادة للتعديل', tone: 'gold' },
};
const when = (iso: string) => {
  const d = new Date(iso);
  const day = d.toLocaleDateString('ar-EG-u-nu-latn', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric', timeZone: 'Africa/Cairo' });
  return `${day}، الساعة ${d.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit', hourCycle: 'h23', timeZone: 'Africa/Cairo' })}`;
};
const GENDER_AR: Record<string, string> = { m: 'ذكور', f: 'إناث', mixed: 'مختلطة' };

export default async function CourseRequestPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();
  const { data, error } = await supabase.rpc('get_course_request', { p_id: id });
  if (error || !data) notFound();
  const r = data as CourseRequest;
  const mine = r.teacher_id === me.profile.id;
  // تاريخ الاعتماد بارزاً (D300): آخر موافقة في السلسلة
  const approvedAt = r.status === 'approved' ? r.workflow?.actions.filter((a) => a.action === 'approve').at(-1)?.at : undefined;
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
        {approvedAt ? (
          <div className="rounded-2xl border-2 border-gold bg-gold-soft px-5 py-4">
            <div className="text-sm font-bold text-gold-700">تاريخ الاعتماد :</div>
            <div className="text-xl font-extrabold text-navy">{when(approvedAt)}</div>
          </div>
        ) : null}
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
          <section className="overflow-hidden rounded-2xl border border-navy bg-white shadow-card">
            <h2 className="bg-gold px-5 py-3 text-lg font-extrabold text-navy">سجل القرارات</h2>
            <ol className="divide-y divide-line">
              {r.workflow.actions.map((a) => (
                <li key={a.at} className="grid gap-2 px-5 py-3 even:bg-navy-50 sm:grid-cols-[9rem_1fr_auto] sm:items-center">
                  <div><Badge tone={ACTION[a.action]?.tone ?? 'gray'}>{ACTION[a.action]?.label ?? a.action}</Badge></div>
                  <div className="font-bold text-navy">{a.actor}</div>
                  <time dateTime={a.at} className="text-sm font-bold text-gold-700">{when(a.at)}</time>
                  {a.comment ? <p className="text-sm text-ink sm:col-span-3"><span className="font-bold text-gold-700">الملاحظة :</span> {a.comment}</p> : null}
                </li>
              ))}
            </ol>
          </section>
        ) : null}
      </div>
    </>
  );
}
