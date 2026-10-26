import type { ReactNode } from 'react';
import { AppShell, type NavGroup, type Section } from '@/components/AppShell';
import { ROLE_LABELS_AR } from '@/lib/gate';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';

export default async function AppLayout({ children }: { children: ReactNode }) {
  const { me } = await requireSession();

  // القائمة للعرض فقط؛ كل صفحة ودالة تفحص الصلاحية في قاعدة البيانات بنفسها.
  // الأقسام المتقاربة مدموجة: عنصر واحد في القائمة وتبويبات داخله.
  const isTeacher = me.memberships.some((m) => m.role === 'teacher');
  const canCenters = can(me, 'centers.read');
  const canCircles = can(me, 'circles.read');
  const canStudents = can(me, 'students.read');
  const canStaff = can(me, 'staff.read');
  const canAttendance = can(me, 'teacher_attendance.read');
  const canTemplates = can(me, 'evaluation_templates.manage') || can(me, 'exams.create');
  const canImport = can(me, 'users.create_student') || can(me, 'users.create_staff') || can(me, 'work.record_past_day') || can(me, 'teacher_attendance.correct');

  const academy: NavGroup['items'] = [];
  if (canCenters || canCircles) {
    academy.push({ href: canCenters ? '/centers' : '/circles', label: 'المراكز والحلقات', icon: 'structure', match: ['/centers', '/circles'] });
  }
  if (canStudents) academy.push({ href: '/students', label: 'الطلاب', icon: 'students', match: ['/students', '/import'] });
  else if (canImport) academy.push({ href: '/import', label: 'الاستيراد', icon: 'import', match: ['/import'] });
  if (canStaff || canAttendance) academy.push({ href: canStaff ? '/staff' : '/attendance', label: 'الطاقم والحضور', icon: 'staff', match: ['/staff', '/attendance'] });

  const teaching: NavGroup['items'] = [];
  if (isTeacher) teaching.push({ href: '/today', label: 'يومي', icon: 'today', match: ['/today'] });
  teaching.push({ href: '/exams', label: 'الاختبارات والتقييم', icon: 'exams', match: ['/exams', '/evaluation-templates'] });

  const groups: NavGroup[] = [
    { items: [{ href: '/', label: 'الرئيسية', icon: 'home', match: ['/'] }] },
    ...(academy.length ? [{ title: 'الأكاديمية', items: academy }] : []),
    { title: 'التعليم', items: teaching },
  ];

  const sections: Section[] = [
    {
      match: ['/centers', '/circles'],
      tabs: [...(canCenters ? [{ href: '/centers', label: 'المراكز' }] : []), ...(canCircles ? [{ href: '/circles', label: 'الحلقات والدورات' }] : [])],
    },
    {
      match: ['/students', '/import'],
      tabs: [...(canStudents ? [{ href: '/students', label: 'الطلاب' }] : []), ...(canImport ? [{ href: '/import', label: 'استيراد من Excel' }] : [])],
    },
    {
      match: ['/staff', '/attendance'],
      tabs: [...(canStaff ? [{ href: '/staff', label: 'الطاقم' }] : []), ...(canAttendance ? [{ href: '/attendance', label: 'حضور المعلمين' }] : [])],
    },
    {
      match: ['/exams', '/evaluation-templates'],
      tabs: [{ href: '/exams', label: 'الاختبارات' }, ...(canTemplates ? [{ href: '/evaluation-templates', label: 'قوالب التقييم' }] : [])],
    },
  ];

  const roles = [...new Set([...me.global_roles, ...me.memberships.map((m) => m.role)])].map((r) => ROLE_LABELS_AR[r] ?? r).join('، ') || 'طالب أو ولي أمر';

  return (
    <AppShell groups={groups} sections={sections} name={me.profile.full_name} roles={roles}>
      {children}
    </AppShell>
  );
}
