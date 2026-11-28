import { LearningHeading } from '@/components/learning/LearningWorkspace';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Badge, btnDanger, btnPrimary, Card, Empty, inputCls } from '@/components/ui';
import { SetUp } from '@/components/UpTarget';
import { applicationFee, applicationStatus, type LearningApplication } from '@/lib/learning-applications';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { ApplicationForm } from '../ApplicationForm';

type ReviewRow = LearningApplication & { student_id: string; email: string; circle: string | null; circle_id: string | null;
  groups: { id: string; name: string; center: string }[] };

export default async function ManageApplicationsPage({ searchParams }: { searchParams: Promise<{ student?: string; status?: string }> }) {
  const { supabase, me } = await requireSession();
  if (!can(me, 'settings.manage')) notFound();
  const query = await searchParams;
  const student = query.student && UUID_RE.test(query.student) ? query.student : null;
  const status = query.status === 'closed' ? 'closed' : 'open';
  const statusLink = (value: string) => `?status=${value}${student ? `&student=${student}` : ''}`;
  const { data, error } = await supabase.rpc('learning_admin_applications', { p_student: student, p_status: status });
  if (error) throw new Error('Unable to load pending learning applications');
  const applications = (data ?? []) as ReviewRow[];
  return (
    <div className="space-y-4">
      <SetUp href={student ? `/students/${student}?tab=info` : '/elrean'} label={student ? 'ملف الطالب' : 'التعلّم الإلكتروني'} />
      <LearningHeading title="مراجعة طلبات الالتحاق" actions={student
        ? <Link href="/elrean/applications/manage" className="text-sm font-bold text-navy underline">عرض طلبات جميع الطلاب</Link>
        : undefined} />
      <nav aria-label="حالة الطلبات" className="inline-flex flex-wrap gap-1 rounded-xl border border-line bg-white p-1">
        <Link className="inline-flex min-h-11 items-center rounded-lg px-4 text-sm font-extrabold text-navy hover:bg-navy-50 aria-[current=page]:bg-gold-soft" aria-current={status === 'open' ? 'page' : undefined} href={statusLink('open')}>الطلبات المفتوحة</Link>
        <Link className="inline-flex min-h-11 items-center rounded-lg px-4 text-sm font-extrabold text-navy hover:bg-navy-50 aria-[current=page]:bg-gold-soft" aria-current={status === 'closed' ? 'page' : undefined} href={statusLink('closed')}>الطلبات المغلقة</Link>
      </nav>
      {!applications.length && <Empty>{status === 'open' ? 'لا توجد طلبات بانتظار المراجعة أو التفعيل.' : 'لا توجد طلبات مغلقة.'}</Empty>}
      {applications.map((app) => (
        <Card key={app.id} title={app.course} action={<Badge tone={app.status === 'active' ? 'green' : 'gray'}>{applicationStatus[app.status]}</Badge>}>
          <div className="mb-3 flex flex-wrap items-center gap-3 text-sm">
            <Link href={`/students/${app.student_id}?tab=info`} className="font-bold text-navy underline">{app.student}</Link>
            <bdi>{app.email}</bdi>
            <span>{applicationFee(app)}</span>
            {app.circle && <span>المجموعة المعتمدة · {app.circle}</span>}
          </div>
          {app.note && <p className="mb-3 whitespace-pre-line text-sm">{app.note}</p>}
          {(app.status === 'pending' || app.status === 'approved') && (
            <div className="grid items-start gap-4 border-t border-line pt-4 lg:grid-cols-2">
              <div className="space-y-4">
                {app.groups.length ? <ApplicationForm key={app.circle_id ?? 'pending'} id={app.id} operation="approve"
                  label={app.status === 'approved' ? 'حفظ المجموعة المختارة' : 'الموافقة على الطلب'}>
                  <label className="block text-sm font-bold">مجموعة الدورة
                    <select name="circle" className={inputCls} defaultValue={app.circle_id ?? ''} required>
                      <option value="">اختر المجموعة</option>
                      {app.groups.map((group) => <option key={group.id} value={group.id}>{group.name} · {group.center}</option>)}
                    </select>
                  </label>
                </ApplicationForm> : <Empty>لا توجد مجموعة نشطة لهذه الدورة ضمن صلاحيات التسجيل.</Empty>}
                {app.status === 'approved' && app.circle_id && (
                  <ApplicationForm id={app.id} operation="activate" buttonClass={btnPrimary}
                    label={app.pricing === 'monthly' ? 'تأكيد السداد وتفعيل الاشتراك' : 'تفعيل الاشتراك المجاني'}>
                    {app.pricing === 'monthly' && <label className="block text-sm font-bold">مرجع السداد المتحقق منه
                      <input name="reference" className={inputCls} maxLength={120} required />
                    </label>}
                  </ApplicationForm>
                )}
              </div>
              <ApplicationForm id={app.id} operation="reject" label="رفض الطلب" buttonClass={btnDanger}>
                <label className="block text-sm font-bold">سبب الرفض الظاهر لصاحب الطلب
                  <input name="note" className={inputCls} maxLength={500} required />
                </label>
              </ApplicationForm>
            </div>
          )}
        </Card>
      ))}
    </div>
  );
}
