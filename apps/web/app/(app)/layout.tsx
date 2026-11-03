import type { ReactNode } from 'react';
import './figma.css';
import { LiveMessages } from '@/components/LiveMessages';
import { AppShell, type NavGroup, type QuickAction, type Section } from '@/components/AppShell';
import { ROLE_LABELS_AR } from '@/lib/gate';
import { can, isAttendanceManager } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { getTemplate } from '@/lib/server/template';

export default async function AppLayout({ children }: { children: ReactNode }) {
  const { me, supabase } = await requireSession();
  const template = await getTemplate();

  // القائمة للعرض فقط؛ كل صفحة ودالة تفحص الصلاحية في قاعدة البيانات بنفسها.
  // الأقسام المتقاربة مدموجة: عنصر واحد في القائمة وتبويبات داخله.
  const isTeacher = me.memberships.some((m) => m.role === 'teacher');
  const canCenters = can(me, 'centers.read');
  const canCircles = can(me, 'circles.read');
  const canStudents = can(me, 'students.read');
  const canStaff = can(me, 'staff.read');
  const manager = isAttendanceManager(me);
  const canAttendance = manager && can(me, 'teacher_attendance.read');
  const canStudentAttendance = manager && can(me, 'attendance.read');
  const canTemplates = can(me, 'evaluation_templates.manage') || can(me, 'exams.create');
  const canImport = can(me, 'users.create_student') || can(me, 'users.create_staff') || can(me, 'work.record_past_day') || can(me, 'teacher_attendance.correct');

  const academy: NavGroup['items'] = [];
  if (canCircles) {
    academy.push({ href: '/sections/hifz', label: 'قسم التحفيظ', icon: 'book', match: ['/sections/hifz'] });
    academy.push({ href: '/sections/courses', label: 'قسم الدورات', icon: 'exams', match: ['/sections/courses'] });
  }
  if (canCenters || canCircles) {
    academy.push({ href: canCenters ? '/centers' : '/circles', label: 'مراكز الأكاديمية', icon: 'structure', match: ['/centers', '/circles'] });
  }
  // المعلمون وكل ما يخصهم تحت عنصر واحد، والطلاب وكل ما يخصهم تحت عنصر واحد (التبويبات داخل الصفحة)
  if (canStaff || canAttendance) academy.push({ href: canStaff ? '/staff' : '/attendance', label: 'المعلمون والطاقم', icon: 'staff', match: ['/staff', '/attendance'] });
  // كتالوج البرامج: للأدوار العامة التي تُنشئ الحلقات والدورات وتسمح بها للمراكز
  if (me.effective_permissions.some((p) => p.permission === 'circles.manage' && p.center_id === null)) academy.push({ href: '/programs', label: 'برامج الأكاديمية', icon: 'exams', match: ['/programs'] });
  if (canStudents || canStudentAttendance || canImport) academy.push({ href: canStudents ? '/students' : canStudentAttendance ? '/student-attendance' : '/import', label: 'الطلاب', icon: 'students', match: ['/students', '/import', '/student-attendance'] });

  const teaching: NavGroup['items'] = [];
  if (isTeacher) teaching.push({ href: '/today', label: 'يومي', icon: 'today', match: ['/today'] });
  if (isTeacher && !manager) {
    teaching.push({ href: '/attendance', label: 'سجل حضوري', icon: 'staff', match: ['/attendance'] });
    teaching.push({ href: '/student-attendance', label: 'حضور طلابي', icon: 'students', match: ['/student-attendance'] });
  }
  teaching.push({ href: '/exams', label: 'الاختبارات والتقييم', icon: 'exams', match: ['/exams', '/evaluation-templates'] });
  if (can(me, 'finance.read')) teaching.push({ href: '/finance', label: 'المالية', icon: 'clipboard', match: ['/finance'] });
  if (me.global_roles.length || me.memberships.length) teaching.push({ href: '/my-payslips', label: 'كشف راتبي', icon: 'clipboard', match: ['/my-payslips'] });
  // الشهادات (المرحلة 8): للطاقم السجل والطلب، وللطالب وولي الأمر شهاداتهم
  if (can(me, 'certificates.read') && (me.global_roles.length || me.memberships.length)) teaching.push({ href: '/certificates', label: 'الشهادات', icon: 'exams', match: ['/certificates'] });
  if (!me.global_roles.length && !me.memberships.length) teaching.push({ href: '/my-certificates', label: 'شهاداتي', icon: 'exams', match: ['/my-certificates'] });
  // نتائج الدورات المعتمدة للطالب وولي الأمر (4C)
  if (!me.global_roles.length && !me.memberships.length) teaching.push({ href: '/my-results', label: 'نتائج الدورات', icon: 'chart', match: ['/my-results'] });
  // التقارير الشهرية وتصديرها (D75، D80): الخادم يحدد ما يظهر لكل مستخدم من حلقات
  const canExportReports = isTeacher || can(me, 'reports.export');
  const canMonthlyReports = isTeacher || can(me, 'recitation.write') || can(me, 'circles.manage');
  // مقاييس الفترة ومقارنة الحلقات والمراكز (10-2) للطاقم ذي stats.read
  const canMetrics = can(me, 'stats.read') && (me.global_roles.length > 0 || me.memberships.length > 0);
  if (canExportReports || canMonthlyReports || canMetrics) {
    teaching.push({ href: canMonthlyReports ? '/reports/monthly' : canExportReports ? '/reports/export' : '/reports/metrics', label: 'التقارير', icon: 'chart', match: ['/reports'] });
  }

  const system: NavGroup['items'] = [];
  if (can(me, 'settings.manage')) system.push({ href: '/settings', label: 'الإعدادات', icon: 'shield', match: ['/settings'] });
  // أمان الحساب لكل مستخدم: كلمة المرور والتحقق بخطوتين الاختياري (D77)
  system.push({ href: '/security', label: 'أمان الحساب', icon: 'shield', match: ['/security'] });

  const isStaffUser = me.global_roles.length > 0 || me.memberships.length > 0;
  const [{ data: unreadRaw }, { data: notifRaw }, { data: pendingRaw }] = await Promise.all([
    supabase.rpc('unread_message_count'),
    supabase.rpc('unread_notification_count'),
    isStaffUser ? supabase.rpc('my_pending_approvals', { p_entity_type: 'request' }) : Promise.resolve({ data: [] }),
  ]);
  const unread = typeof unreadRaw === 'number' ? unreadRaw : 0;
  const notifications = typeof notifRaw === 'number' ? notifRaw : 0;
  const pendingApprovals = Array.isArray(pendingRaw) ? pendingRaw.length : 0;

  const groups: NavGroup[] = [
    { items: [{ href: '/', label: 'الرئيسية', icon: 'home', match: ['/'] }, { href: '/correspondence', label: unread ? `المراسلات (${unread})` : 'المراسلات', icon: 'mail', match: ['/correspondence'] },
      // D85: الطلبيات عنصر مستقل بعدّاد «بانتظار اعتمادي»
      ...(isStaffUser ? [{ href: '/requests', label: pendingApprovals ? `الطلبيات (${pendingApprovals})` : 'الطلبيات', icon: 'clipboard' as const, match: ['/requests', '/settings/workflows'] }] : [])] },
    ...(academy.length ? [{ title: 'الأكاديمية', items: academy }] : []),
    { title: 'التعليم والقرآن', items: teaching },
    ...(system.length ? [{ title: 'النظام', items: system }] : []),
  ];

  const sections: Section[] = [
    {
      match: ['/requests', '/settings/workflows'],
      tabs: [
        { href: '/requests', label: 'الطلبيات' },
        ...(me.global_roles.some((r) => r === 'admin' || r === 'secretary' || r === 'general_supervisor') ? [{ href: '/settings/workflows', label: 'مسارات الاعتماد والأنواع' }] : []),
      ],
    },
    {
      match: ['/reports'],
      tabs: [
        ...(canMonthlyReports ? [{ href: '/reports/monthly', label: 'التقارير الشهرية' }] : []),
        ...(canExportReports ? [{ href: '/reports/export', label: 'تصدير Excel و PDF' }] : []),
        ...(canMetrics ? [{ href: '/reports/metrics', label: 'المقاييس والمقارنة' }] : []),
      ],
    },
    {
      match: ['/correspondence'],
      tabs: [
        { href: '/correspondence', label: unread ? `الرسائل (${unread})` : 'الرسائل' },
        ...(isStaffUser
          ? [
              { href: '/correspondence/minutes', label: 'محاضر الاجتماعات' },
              { href: '/correspondence/circulars', label: 'التعاميم والخطط' },
            ]
          : []),
      ],
    },
    {
      match: ['/students', '/import', '/student-attendance'],
      tabs: [
        ...(canStudents ? [{ href: '/students', label: 'الطلاب' }] : []),
        ...(canStudentAttendance ? [{ href: '/student-attendance', label: 'سجل الحضور' }] : []),
        ...(canImport ? [{ href: '/import', label: 'استيراد من Excel' }] : []),
      ],
    },
    {
      match: ['/staff', '/attendance'],
      tabs: [...(canStaff ? [{ href: '/staff', label: 'المعلمون والطاقم' }] : []), ...(canAttendance ? [{ href: '/attendance', label: 'سجل الحضور' }] : [])],
    },
    {
      match: ['/exams', '/evaluation-templates'],
      tabs: [{ href: '/exams', label: 'الاختبارات' }, ...(canTemplates ? [{ href: '/evaluation-templates', label: 'قوالب التقييم' }] : [])],
    },
  ];

  // المركز الحالي في الشريط العلوي: كل المراكز لمن له دور عام، وإلا مركز عضويته (ومعه العدد إن تعددت)
  let centerLabel = 'كل المراكز';
  if (!me.global_roles.length && me.memberships.length) {
    const { data: centers } = await supabase.from('centers').select('id, name').in('id', me.memberships.map((m) => m.center_id));
    const names = (centers ?? []).map((c) => c.name);
    centerLabel = names.length > 1 ? `${names[0]} (+${names.length - 1})` : names[0] ?? 'مركزي';
  } else if (!me.global_roles.length) {
    centerLabel = 'مركزي';
  }
  const now = new Date();
  const dateLine = `${now.toLocaleDateString('ar-EG', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' })} | ${now.toLocaleDateString('ar-SA-u-ca-islamic-umalqura', { day: 'numeric', month: 'long', year: 'numeric' })}`;

  const quick: QuickAction[] = [];
  if (isTeacher) quick.push({ href: '/today', label: 'تسجيل حضوري وأعمال اليوم' });
  if (can(me, 'users.create_student')) quick.push({ href: '/students', label: 'إضافة طالب' });
  if (can(me, 'exams.create')) quick.push({ href: '/exams', label: 'اختبار جديد' });
  if (can(me, 'circles.manage')) quick.push({ href: '/circles', label: 'إدارة الحلقات' });
  if (canImport) quick.push({ href: '/import', label: 'استيراد من Excel' });

  const roles = [...new Set([...me.global_roles, ...me.memberships.map((m) => m.role)])].map((r) => ROLE_LABELS_AR[r] ?? r).join('، ') || 'طالب أو ولي أمر';

  return (
    <div data-theme={template} className="min-h-screen bg-paper">
    <AppShell groups={groups} sections={sections} name={me.profile.full_name} roles={roles} centerLabel={centerLabel} dateLine={dateLine} quick={quick} notifications={notifications}>
      {children}
    </AppShell>
    <LiveMessages />
    </div>
  );
}
