// صفحة الفعالية (D141، spec/55): تفاصيلها وخطها الزمني، وإجراءات كل دور بحسب حالتها، والمكرَّمون، والصور الاختيارية.
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, Card, Notice, PageHeader } from '@/components/ui';
import { SetUp } from '@/components/UpTarget';
import { ACTIVITY_STATUS, slashDay, timeRange, type Activity } from '@/lib/activities';
import { circleHref } from '@/lib/circle-href';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { ActivityPanel } from './ActivityPanel';

const when = (t: string | null) => (t ? new Date(t).toLocaleString('ar-EG', { day: 'numeric', month: 'long', hour: '2-digit', minute: '2-digit' }) : '');

export default async function ActivityPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase, me } = await requireSession();
  const { data, error } = await supabase.rpc('get_activity', { p_id: id });
  if (error || !data) notFound();
  const a = data as Activity;

  const [{ data: enr }, { data: templates }] = await Promise.all([
    a.can.honorees
      ? supabase.from('enrollments').select('students(id, profiles!students_profile_id_fkey(full_name))').eq('circle_id', a.circle_id).eq('status', 'active')
      : Promise.resolve({ data: [] }),
    a.status === 'done' && can(me, 'certificates.request', a.center_id) ? supabase.rpc('active_certificate_templates') : Promise.resolve({ data: [] }),
  ]);
  const students = ((enr ?? []) as unknown as { students: { id: string; profiles: { full_name: string } } | null }[])
    .filter((e) => e.students)
    .map((e) => ({ id: e.students!.id, name: e.students!.profiles.full_name }))
    .sort((x, y) => x.name.localeCompare(y.name, 'ar'));
  const honorTemplates = ((templates ?? []) as { id: string; kind: string; name: string }[]).filter((t) => t.kind === 'honor');
  const st = ACTIVITY_STATUS[a.status] ?? { label: a.status, tone: 'gray' as const };

  const steps: [string, string | null, string | null][] = [
    ['أُعِدّت', a.created_by_name, a.created_at],
    ['أُرسلت للاعتماد', null, a.submitted_at],
    [a.status === 'rejected' ? 'رُفضت' : a.status === 'returned' ? 'أُعيدت للتعديل' : 'اعتُمدت', a.decided_by_name, a.decided_at],
    ['أقرّ المعلم بالتنفيذ', a.teacher_done_by_name, a.teacher_done_at],
    ['أكّد المشرف التنفيذ', a.supervisor_done_by_name, a.supervisor_done_at],
  ];

  return (
    <>
      <SetUp href={`${circleHref(a.circle)}?tab=activities`} label={a.circle.name} />
      <PageHeader title={a.title} subtitle={`${a.kind_ar} · ${a.circle.name} · ${a.center}`} actions={<Badge tone={st.tone}>{st.label}</Badge>} />
      <div className="grid gap-6 lg:grid-cols-3">
        <div className="space-y-6 lg:col-span-2">
          <Card title="تفاصيل الفعالية">
            <dl className="grid gap-x-6 gap-y-3 text-sm sm:grid-cols-2">
              <div>
                <dt className="font-bold text-gold-700">التاريخ :</dt>
                <dd className="text-navy">
                  {slashDay(a.date)} {timeRange(a.time_from, a.time_to)}
                </dd>
              </div>
              <div>
                <dt className="font-bold text-gold-700">المكان :</dt>
                <dd className="text-navy">{a.place ?? '—'}</dd>
              </div>
              <div>
                <dt className="font-bold text-gold-700">الحلقة :</dt>
                <dd>
                  <Link href={`${circleHref(a.circle)}?tab=activities`} className="font-bold text-navy hover:underline">
                    {a.circle.name}
                  </Link>
                </dd>
              </div>
              {a.needs ? (
                <div>
                  <dt className="font-bold text-gold-700">الاحتياجات :</dt>
                  <dd className="text-navy">{a.needs}</dd>
                </div>
              ) : null}
              {a.details ? (
                <div className="sm:col-span-2">
                  <dt className="font-bold text-gold-700">التفاصيل :</dt>
                  <dd className="whitespace-pre-line text-navy">{a.details}</dd>
                </div>
              ) : null}
              {a.teacher_report || a.attendees !== null ? (
                <div className="sm:col-span-2">
                  <dt className="font-bold text-gold-700">تقرير التنفيذ :</dt>
                  <dd className="whitespace-pre-line text-navy">
                    {a.attendees !== null ? `عدد الحضور: ${a.attendees}. ` : ''}
                    {a.teacher_report ?? ''}
                  </dd>
                </div>
              ) : null}
              {a.decision_note ? (
                <div className="sm:col-span-2">
                  <dt className="font-bold text-gold-700">ملاحظة المشرف :</dt>
                  <dd className="text-navy">{a.decision_note}</dd>
                </div>
              ) : null}
              {a.close_reason ? (
                <div className="sm:col-span-2">
                  <dt className="font-bold text-gold-700">{a.status === 'not_done' ? 'سبب عدم التنفيذ :' : 'سبب الإلغاء :'}</dt>
                  <dd className="text-navy">{a.close_reason}</dd>
                </div>
              ) : null}
            </dl>
          </Card>
          {a.status === 'submitted' && !a.has_supervisor ? <Notice kind="error">لا مشرف نشط لهذا المركز؛ تبقى الفعالية بانتظار الاعتماد حتى يُعيَّن مشرف.</Notice> : null}
          <ActivityPanel a={a} students={students} honorTemplates={honorTemplates} today={new Date().toISOString().slice(0, 10)} />
        </div>
        <Card title="مسار الفعالية">
          <ol className="space-y-3 text-sm">
            {steps
              .filter(([, , t]) => t)
              .map(([label, who, t]) => (
                <li key={label} className="border-s-2 border-gold ps-3">
                  <div className="font-bold text-navy">{label}</div>
                  <div className="text-ink-muted">
                    {who ? `${who} · ` : ''}
                    {when(t)}
                  </div>
                </li>
              ))}
          </ol>
        </Card>
      </div>
    </>
  );
}
