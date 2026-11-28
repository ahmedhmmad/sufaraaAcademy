import Link from 'next/link';
import { LearningIcon, type LearningIconName } from '@/components/learning/LearningIcon';
import { applicationStatus, type LearningApplication } from '@/lib/learning-applications';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';

type Destination = { href: string; title: string; text: string; icon: LearningIconName };

const learnerActions: Destination[] = [
  { href: '/elrean/my-courses', title: 'دوراتي', text: 'الاشتراكات وتواريخ انتهائها', icon: 'book' },
  { href: '/elrean/applications', title: 'طلبات التحاقي', text: 'حالة الطلبات والموافقات', icon: 'people' },
  { href: '/elrean/schedule', title: 'مواعيد التعلّم', text: 'الأوقات المتاحة والحجوزات المؤكدة', icon: 'calendar' },
];
const adminActions: Destination[] = [
  { href: '/elrean/applications/manage', title: 'طلبات الالتحاق', text: 'مراجعة الطلبات وتفعيل الاشتراكات', icon: 'people' },
  { href: '/elrean/catalog/manage', title: 'عروض الدورات', text: 'إعداد عروض الكتالوج ونشرها', icon: 'book' },
  { href: '/elrean/schedule/manage', title: 'جداول المجموعات', text: 'إتاحة الحصص وتعديل مواعيدها', icon: 'calendar' },
  { href: '/elrean/settings', title: 'إعدادات اللقاءات', text: 'مزوّدو اللقاءات وحسابات المعلمين', icon: 'settings' },
];

export default async function LearningHome() {
  const { me, supabase } = await requireSession();
  const administrator = can(me, 'settings.manage');
  const teacher = me.memberships.some((membership) => membership.role === 'teacher');
  const actions = administrator ? adminActions : teacher
    ? [{ ...learnerActions[2]!, text: 'نشر أوقاتك ومتابعة حجوزات الطلاب' }, ...learnerActions.slice(0, 2)]
    : learnerActions;
  const applications = administrator
    ? await supabase.rpc('learning_admin_applications', { p_student: null, p_status: 'open' })
    : teacher ? null : await supabase.rpc('my_learning_applications');
  const recent = applications && !applications.error ? (applications.data as LearningApplication[] | null)?.slice(0, 3) ?? [] : null;
  const applicationHref = administrator ? '/elrean/applications/manage' : '/elrean/applications';

  return (
    <div className="space-y-8">
      <header className="flex flex-wrap items-end justify-between gap-5 rounded-2xl border border-line bg-white p-6 shadow-lift sm:p-9">
        <div className="min-w-0">
          <p className="mb-2 text-sm font-extrabold text-gold-700">
            {administrator ? 'إدارة التعلّم الإلكتروني' : teacher ? 'مساحة المعلّم' : 'التعلّم الإلكتروني'}
          </p>
          <h1 className="break-words text-3xl font-extrabold leading-tight text-navy sm:text-4xl">أهلًا، {me.profile.full_name}</h1>
        </div>
        <Link href={administrator ? '/elrean/applications/manage' : teacher ? '/elrean/schedule' : '/elrean/catalog'}
          className="inline-flex min-h-12 items-center gap-3 rounded-xl bg-navy px-5 font-extrabold text-white hover:bg-navy-900">
          {administrator ? 'مراجعة الطلبات' : teacher ? 'إدارة مواعيدي' : 'استكشف الدورات'} <LearningIcon name="arrow" />
        </Link>
      </header>

      <div className="grid gap-4 sm:grid-cols-2">
        {actions.map(({ href, icon, title, text }) => (
          <Link key={href} href={href} className="flex min-h-28 items-center gap-4 rounded-2xl border border-line bg-white p-5 hover:border-gold sm:p-6">
            <span className="grid h-12 w-12 shrink-0 place-items-center rounded-xl bg-gold-soft text-gold-700"><LearningIcon name={icon} /></span>
            <div className="min-w-0 flex-1">
              <h2 className="text-lg font-extrabold text-navy">{title}</h2>
              <p className="text-sm text-ink-muted">{text}</p>
            </div>
            <span className="shrink-0 text-navy"><LearningIcon name="arrow" /></span>
          </Link>
        ))}
      </div>

      {recent && (
        <section className="overflow-hidden rounded-2xl border border-line bg-white" aria-labelledby="elrean-recent-applications">
          <div className="flex flex-wrap items-center justify-between gap-3 border-b border-line px-5 py-3">
            <h2 id="elrean-recent-applications" className="text-lg font-extrabold text-navy">{administrator ? 'أحدث الطلبات المفتوحة' : 'آخر طلبات التحاقي'}</h2>
            <Link href={applicationHref} className="font-bold text-navy underline underline-offset-4">عرض الطلبات</Link>
          </div>
          {recent.length ? <ul className="divide-y divide-line">
            {recent.map((app) => (
              <li key={app.id} className="flex flex-wrap items-center justify-between gap-3 px-5 py-4">
                <div>
                  <p className="font-extrabold text-navy">{app.course}</p>
                  <p className="text-sm text-ink-muted">{app.student}</p>
                </div>
                <span className="rounded-full bg-navy-50 px-3 py-1 text-sm font-bold text-navy">{applicationStatus[app.status]}</span>
              </li>
            ))}
          </ul> : <p className="p-5 text-sm text-ink-muted">{administrator ? 'لا توجد طلبات مفتوحة.' : 'لا توجد طلبات التحاق لهذا الحساب.'}</p>}
        </section>
      )}
    </div>
  );
}
