import type { ReactNode } from 'react';
import './figma.css';
import { LiveMessages } from '@/components/LiveMessages';
import { AppShell, type NavEntry, type NavGroup, type QuickAction, type Section } from '@/components/AppShell';
import { RoleSwitcher } from '@/components/RoleSwitcher';
import { ViewAsBar, ViewAsForm, ViewAsSync } from '@/components/ViewAs';
import { getRoleTitles } from '@/lib/server/role-titles';
import { getPendingActions } from '@/lib/server/pending-actions';
import { can, isAttendanceManager, isPermissionsManager, screenHidden, studentsView } from '@/lib/me';
import { SCREENS, screenOfPath } from '@/lib/screens';
import { requireSession } from '@/lib/server/session';
import { getTemplate } from '@/lib/server/template';

export default async function AppLayout({ children }: { children: ReactNode }) {
  const { me, supabase, viewAs } = await requireSession();
  const isStaffUser = me.global_roles.length > 0 || me.memberships.length > 0;
  const [{ data: unreadRaw }, { data: notifRaw }, { data: pendingRaw }, { data: centers }, RT, template] = await Promise.all([
    supabase.rpc('unread_message_count'),
    supabase.rpc('unread_notification_count'),
    isStaffUser ? getPendingActions(supabase) : { data: [] },
    !me.global_roles.length && me.memberships.length
      ? supabase.from('centers').select('name').in('id', me.memberships.map((m) => m.center_id))
      : { data: [] },
    getRoleTitles(supabase),
    getTemplate(),
  ]);

  // القائمة للعرض فقط؛ كل صفحة ودالة تفحص الصلاحية في قاعدة البيانات بنفسها.
  // الأقسام المتقاربة مدموجة: عنصر واحد في القائمة وتبويبات داخله.
  const isTeacher = me.memberships.some((m) => m.role === 'teacher');
  const canCenters = can(me, 'centers.read');
  const canCircles = can(me, 'circles.read');
  // D159: شاشة الطلاب تُخفى عمّن أخفاها دوره (السكرتير العام)، والصلاحية في القاعدة باقية
  // ومن جمعه مع دور المعلم يرى طلاب حلقاته فقط ('own') بلا سجل حضور الطلاب العام
  const students = studentsView(me);
  const studentsHidden = students === 'none';
  const canStudents = !studentsHidden && can(me, 'students.read');
  const canStaff = can(me, 'staff.read');
  const manager = isAttendanceManager(me);
  const canAttendance = manager && can(me, 'teacher_attendance.read');
  const canStudentAttendance = students === 'full' && manager && can(me, 'attendance.read');
  const canTemplates = can(me, 'evaluation_templates.manage') || can(me, 'exams.create');
  const canImport = can(me, 'users.create_student') || can(me, 'users.create_staff') || can(me, 'work.record_past_day') || can(me, 'teacher_attendance.correct');
  // المعلم وحده (لا مشرف ولا إدارة): قائمته بترتيب D153
  const teacherOnly = isTeacher && !manager;
  const teacherCenters = [...new Set(me.memberships.filter((m) => m.role === 'teacher').map((m) => m.center_id))];

  // spec/32 (D98): القائمة بحسب العمل: المراكز والحلقات، ثم التقييم والإنجاز، ثم الإدارة، ثم الأدوات، ثم حسابي
  const canPrograms = me.effective_permissions.some((p) => p.permission === 'circles.manage' && p.center_id === null);
  const canExportReports = isTeacher || can(me, 'reports.export');
  const canMonthlyReports = isTeacher || can(me, 'recitation.write') || can(me, 'circles.manage');
  // D164: المعلم يملك stats.read بنطاق حلقاته فلا تظهر في can() بلا مركز؛ المقاييس ولوحة الأوائل تشمل حلقاته
  const canMetrics = (can(me, 'stats.read') || isTeacher) && isStaffUser;

  const structure: NavGroup['items'] = [];
  if (teacherOnly) {
    // D153: مركزي، والطلاب («طلابي» بدل «حضور طلابي»)، وسجل حضوري
    structure.push({ href: teacherCenters.length === 1 ? `/centers/${teacherCenters[0]}` : '/centers', label: 'مركزي', icon: 'structure', match: ['/centers', '/circles', '/sections', '/programs'] });
    structure.push({ href: '/students', label: 'الطلاب', icon: 'students', match: ['/students', '/student-attendance'] });
    structure.push({ href: '/attendance', label: 'سجل حضوري', icon: 'staff', match: ['/attendance'] });
  } else {
    if (canCenters || canCircles) structure.push({ href: canCenters ? '/centers' : '/circles', label: 'المراكز', icon: 'structure', match: ['/centers', '/circles', '/sections', '/programs'] });
    if (canStudents || canStudentAttendance) structure.push({ href: canStudents ? '/students' : '/student-attendance', label: 'الطلاب', icon: 'students', match: ['/students', '/student-attendance'] });
    else if (isTeacher) structure.push({ href: '/student-attendance', label: 'حضور طلابي', icon: 'students', match: ['/student-attendance'] });
    if (canStaff || canAttendance) structure.push({ href: canStaff ? '/staff' : '/attendance', label: 'المعلمون والطاقم', icon: 'staff', match: ['/staff', '/attendance'] });
    else if (isTeacher) structure.push({ href: '/attendance', label: 'سجل حضوري', icon: 'staff', match: ['/attendance'] });
  }

  // spec/125: المشرف الذي يدرّس لا يرى شاشة المعلم الرئيسية، فيصل إلى طلبات دوراته من القائمة
  if (isTeacher && manager && can(me, 'courses.request')) structure.push({ href: '/course-requests', label: 'طلبات دوراتي', icon: 'clipboard', match: ['/course-requests'] });

  const evaluation: NavGroup['items'] = [];
  if (isTeacher || !isStaffUser || can(me, 'settings.manage')) evaluation.push({ href: '/elrean', label: 'التعلّم الإلكتروني', icon: 'chart', match: ['/elrean'] });
  if (isStaffUser) evaluation.push({ href: '/exams', label: 'الاختبارات', icon: 'exams', match: ['/exams', '/evaluation-templates'] });
  else {
    evaluation.push({ href: '/exams', label: 'نتائج الاختبارات', icon: 'exams', match: ['/exams'] });
    evaluation.push({ href: '/my-results', label: 'نتائج الدورات', icon: 'chart', match: ['/my-results'] });
  }
  if (can(me, 'certificates.read') && isStaffUser) evaluation.push({ href: '/certificates', label: 'الشهادات', icon: 'star', match: ['/certificates'] });
  if (!isStaffUser) evaluation.push({ href: '/my-certificates', label: 'شهاداتي', icon: 'star', match: ['/my-certificates'] });
  const canWeeklyReport = can(me, 'weekly_report.manage');
  if (canExportReports || canMonthlyReports || canMetrics || canWeeklyReport) {
    evaluation.push({ href: canMonthlyReports ? '/reports/monthly' : canExportReports ? '/reports/export' : canMetrics ? '/reports/metrics' : '/reports/weekly', label: 'التقارير', icon: 'chart', match: ['/reports'] });
  }

  const unread = typeof unreadRaw === 'number' ? unreadRaw : 0;
  const notifications = typeof notifRaw === 'number' ? notifRaw : 0;
  const pendingCount = Array.isArray(pendingRaw) ? pendingRaw.length : 0;

  const admin: NavGroup['items'] = [];
  if (isStaffUser) admin.push({ href: '/requests', label: 'الطلبيات', icon: 'clipboard', match: ['/requests', '/settings/workflows'] });
  if (can(me, 'finance.read')) admin.push({ href: '/finance', label: 'المالية', icon: 'clipboard', match: ['/finance'] });
  const messagesItem: NavEntry = { href: '/correspondence', label: unread ? `المراسلات (${unread})` : 'المراسلات', icon: 'mail', match: ['/correspondence'] };
  // D153: المراسلات تصعد إلى أعلى قائمة المعلم
  if (!teacherOnly) admin.push(messagesItem);
  if (isStaffUser) admin.push({ href: '/correspondence/minutes', label: 'الأرشيف', icon: 'book', match: ['/correspondence/minutes', '/correspondence/circulars', '/correspondence/whatsapp'] });

  const tools: NavGroup['items'] = [];
  if (canImport) tools.push({ href: '/import', label: 'استيراد من Excel', icon: 'import', match: ['/import'] });
  if (isStaffUser && can(me, 'sync.review')) tools.push({ href: '/sync-rejections', label: 'مرفوضات التطبيق', icon: 'alert', match: ['/sync-rejections'] });
  if (can(me, 'settings.manage')) tools.push({ href: '/settings', label: 'الإعدادات', icon: 'shield', match: ['/settings'] });
  // D197: سجل التعديلات لمن يملك audit.read
  if (isStaffUser && can(me, 'audit.read')) tools.push({ href: '/audit-log', label: 'سجل التعديلات', icon: 'clipboard', match: ['/audit-log'] });
  // D160: الصلاحيات (الأدوار والشاشات والمستخدمون) لمدير النظام ومدير الأكاديمية
  if (isPermissionsManager(me)) tools.push({ href: '/settings/permissions', label: 'الصلاحيات', icon: 'shield', match: ['/settings/permissions'] });

  const mine: NavGroup['items'] = [];
  if (isStaffUser) mine.push({ href: '/my-payslips', label: 'كشف راتبي', icon: 'clipboard', match: ['/my-payslips'] });
  if (isTeacher) mine.push({ href: '/my-profile', label: 'بياناتي', icon: 'staff', match: ['/my-profile'] });
  mine.push({ href: '/notifications', label: notifications ? `الإشعارات (${notifications})` : 'الإشعارات', icon: 'bell', match: ['/notifications'] });
  mine.push({ href: '/security', label: 'أمان الحساب', icon: 'shield', match: ['/security'] });

  const top: NavGroup['items'] = [{ href: '/', label: 'الرئيسية', icon: 'home', match: ['/'] }];
  if (teacherOnly) top.push(messagesItem);
  else if (isStaffUser) top.push({ href: '/pending', label: pendingCount ? `بانتظار إجرائي (${pendingCount})` : 'بانتظار إجرائي', icon: 'alert', match: ['/pending'] });
  if (isTeacher) top.push({ href: '/today', label: 'يومي', icon: 'today', match: ['/today'] });

  // D160: ما أُخفي من «الصلاحيات» يسقط من القائمة والتبويبات والإجراءات السريعة (والطلاب بحسب studentsView أعلاه)
  const hiddenScreens = SCREENS.map((s) => s.code).filter((c) => c !== 'students' && screenHidden(me, c));
  const shown = (href: string) => !hiddenScreens.includes(screenOfPath(href) ?? '');
  const groups: NavGroup[] = [
    { items: top },
    { title: 'المراكز', items: structure.filter((i) => shown(i.href)) },
    { title: 'التقييم والإنجاز', items: evaluation.filter((i) => shown(i.href)) },
    { title: 'الإدارة والتواصل', items: admin.filter((i) => shown(i.href)) },
    { title: 'الأدوات', items: tools.filter((i) => shown(i.href)) },
    { title: 'حسابي', items: mine },
  ].filter((g) => g.items.length);

  const sections: Section[] = [
    {
      match: ['/correspondence/minutes', '/correspondence/circulars', '/correspondence/whatsapp'],
      tabs: [
        { href: '/correspondence/minutes', label: 'محاضر الاجتماعات' },
        { href: '/correspondence/circulars', label: 'التعاميم والكتب' },
        ...(can(me, 'whatsapp.send') ? [{ href: '/correspondence/whatsapp', label: 'رسائل الواتساب' }] : []),
      ],
    },
    {
      match: ['/centers', '/circles', '/sections', '/programs'],
      tabs: [
        ...(canCenters ? [{ href: '/centers', label: 'المراكز' }] : []),
        ...(canCircles ? [{ href: '/sections/hifz', label: 'حلقات التحفيظ' }, { href: '/sections/courses', label: 'الدورات' }] : []),
        ...(canPrograms ? [{ href: '/programs', label: 'برامج الأكاديمية' }] : []),
      ],
    },
    {
      match: ['/requests', '/settings/workflows'],
      tabs: [
        { href: '/requests', label: 'الطلبيات' },
        ...(me.global_roles.some((r) => r === 'admin' || r === 'academy_director' || r === 'secretary' || r === 'general_supervisor') ? [{ href: '/settings/workflows', label: 'مسارات الاعتماد والأنواع' }] : []),
      ],
    },
    {
      match: ['/reports'],
      tabs: [
        ...(canMonthlyReports ? [{ href: '/reports/monthly', label: 'التقارير الشهرية' }] : []),
        ...(canMetrics ? [{ href: '/reports/leaderboard', label: 'لوحة الأوائل' }] : []),
        ...(canMetrics ? [{ href: '/reports/metrics', label: 'المقاييس والمقارنة' }] : []),
        ...(canMetrics ? [{ href: '/reports/activity', label: 'متابعة التسجيل' }] : []),
        ...(canWeeklyReport ? [{ href: '/reports/weekly', label: 'التقارير الإدارية' }] : []),
        ...(can(me, 'audit.read') ? [{ href: '/reports/inactive', label: 'استخدام الموقع' }] : []),
        ...(canExportReports ? [{ href: '/reports/export', label: 'تصدير Excel و PDF' }] : []),
      ],
    },
    {
      match: ['/students', '/student-attendance'],
      tabs: [...(canStudents ? [{ href: '/students', label: 'الطلاب' }] : []), ...(canStudentAttendance ? [{ href: '/student-attendance', label: 'سجل الحضور' }] : [])],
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
  const names = (centers ?? []).map((c) => c.name);
  const centerLabel = me.global_roles.length
    ? 'كل المراكز'
    : names.length > 1 ? `${names[0]} (+${names.length - 1})` : names[0] ?? 'مركزي';
  const now = new Date();
  const dateLine = `${now.toLocaleDateString('ar-EG', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' })} | ${now.toLocaleDateString('ar-SA-u-ca-islamic-umalqura', { day: 'numeric', month: 'long', year: 'numeric' })}`;

  const quick: QuickAction[] = [];
  // spec/32 ب-4: إجراءات بحسب الدور، وما ينتظر القرار أولاً
  if (isTeacher) quick.push({ href: '/today', label: 'تسجيل حضوري وأعمال اليوم' });
  if (pendingCount) quick.push({ href: '/pending', label: `بانتظار إجرائي (${pendingCount})` });
  if (me.memberships.some((m) => m.role === 'center_supervisor')) quick.push({ href: '/reports/monthly', label: 'التقارير الشهرية واعتمادها' });
  if (canCenters && me.global_roles.length) quick.push({ href: '/centers', label: 'إضافة مركز' });
  if (canStudents && can(me, 'users.create_student')) quick.push({ href: '/students', label: 'إضافة طالب' });
  if (can(me, 'exams.create')) quick.push({ href: '/exams', label: 'اختبار جديد' });
  if (canImport) quick.push({ href: '/import', label: 'استيراد من Excel' });

  const roleOptions = (me.available_roles ?? []).map((r) => ({ key: r, label: RT[r] ?? r }));
  const roles = me.available_roles?.length ? me.available_roles.map((r) => RT[r] ?? r).join('، ') : 'طالب أو ولي أمر';
  const switcher = roleOptions.length > 1 && me.active_role ? <RoleSwitcher options={roleOptions} active={me.active_role} preview={!!viewAs} /> : null;
  // «عرض ك» (spec/118): الخانة لمدير النظام وحده (في منظوره مديراً)، وأثناء المعاينة شريط الرجوع مكانها
  const viewAsSlot = viewAs
    ? <ViewAsBar name={me.profile.full_name} roles={roles} note={viewAs.locked ? 'موقعه مقفل حتى يحدّث بياناته' : null} />
    : me.global_roles.includes('admin') ? <ViewAsForm /> : null;

  return (
    <div data-theme={template} data-view-as={viewAs?.session} className="min-h-screen bg-paper">
    <AppShell teacherOnly={teacherOnly} groups={groups} sections={sections.map((s) => ({ ...s, tabs: s.tabs.filter((t) => shown(t.href)) }))} name={me.profile.full_name} roles={roles} centerLabel={centerLabel} dateLine={dateLine} quick={quick.filter((q) => shown(q.href))} notifications={notifications} studentSearch={!studentsHidden} hiddenScreens={hiddenScreens} roleSwitcher={switcher} viewAs={viewAsSlot} viewing={!!viewAs}>
      {children}
    </AppShell>
    {me.available_roles.includes('admin') || viewAs ? <ViewAsSync session={viewAs?.session ?? null} /> : null}
    {viewAs ? null : <LiveMessages />}
    </div>
  );
}
