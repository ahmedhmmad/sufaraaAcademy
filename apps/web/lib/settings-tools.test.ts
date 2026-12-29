import { describe, expect, it } from 'vitest';
import { settingsTools } from './settings-tools';

type Subject = Parameters<typeof settingsTools>[0];
const me = (over: Partial<Subject> & { permissions?: string[] }): Subject => ({
  global_roles: [],
  memberships: [],
  effective_permissions: (over.permissions ?? []).map((permission) => ({ permission, center_id: null })),
  ...over,
});
const hrefs = (s: Subject, staff = true) => settingsTools(s, staff).map((t) => t.href);

describe('أدوات الإعدادات (D301)', () => {
  it('AC-ST1 مشرف المركز: الاستيراد والمرفوضات فقط', () => {
    expect(hrefs(me({ permissions: ['users.create_student', 'sync.review'] }))).toEqual(['/import', '/sync-rejections']);
  });
  it('مدير النظام: الأربع', () => {
    const s = me({ global_roles: ['admin'], permissions: ['users.create_staff', 'sync.review', 'audit.read'] });
    expect(hrefs(s)).toEqual(['/import', '/sync-rejections', '/settings/permissions', '/audit-log']);
  });
  it('AC-ST2 بلا صلاحية: لا شيء', () => {
    expect(hrefs(me({}))).toEqual([]);
  });
  it('AC-ST3 الشاشة المخفية لا تظهر، وإخفاء «الإعدادات» لا يخفي الأدوات', () => {
    const s = me({ permissions: ['users.create_student', 'sync.review'], user_screens: { sync: true, settings: true } });
    expect(hrefs(s)).toEqual(['/import']);
  });
  it('غير الموظف: لا مرفوضات ولا سجل', () => {
    expect(hrefs(me({ permissions: ['sync.review', 'audit.read'] }), false)).toEqual([]);
  });
});
