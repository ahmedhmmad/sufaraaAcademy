// D301 (spec/133): أدوات النظام التي تجمعها «الإعدادات». العرض والتنقل فقط؛ الصلاحيات تفرضها القاعدة.
import { can, isPermissionsManager, screenHidden, type ScreenRules } from './me';
import { screenOfPath } from './screens';
import type { MeFull } from './me';

type Subject = Pick<MeFull, 'global_roles' | 'memberships' | 'effective_permissions'> & ScreenRules;

export interface SettingsTool {
  href: string;
  title: string;
  text: string;
  icon: 'import' | 'alert' | 'shield' | 'clipboard';
}

export function canImport(me: Subject): boolean {
  return can(me, 'users.create_student') || can(me, 'users.create_staff') || can(me, 'work.record_past_day') || can(me, 'teacher_attendance.correct');
}

export function settingsTools(me: Subject, isStaffUser: boolean): SettingsTool[] {
  const all: (SettingsTool & { show: boolean })[] = [
    { href: '/import', title: 'الاستيراد من Excel', text: 'المعلمون والطلاب (مع حلقاتهم)، وأعمال الطلاب، وحضور المعلمين', icon: 'import', show: canImport(me) },
    { href: '/sync-rejections', title: 'مرفوضات التطبيق', text: 'ما رفضه الخادم مما سجّله المعلم دون اتصال: يُعاد تقديمه أو يُغلق بسبب', icon: 'alert', show: isStaffUser && can(me, 'sync.review') },
    { href: '/settings/permissions', title: 'الصلاحيات', text: 'الأدوار، والشاشات الظاهرة لكل دور، واستثناءات المستخدمين', icon: 'shield', show: isPermissionsManager(me) },
    { href: '/audit-log', title: 'سجل التعديلات', text: 'كل إضافة وتعديل وحذف بقيمها قبل وبعد، والدخول والخروج', icon: 'clipboard', show: isStaffUser && can(me, 'audit.read') },
  ];
  return all
    .filter((t) => t.show && !screenHidden(me, screenOfPath(t.href)))
    .map(({ show: _show, ...t }) => t);
}
