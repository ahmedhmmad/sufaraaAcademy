import { describe, expect, it } from 'vitest';
import { can, centersWith, screenHidden, studentsView } from './me';

const A = 'c0000000-0000-4000-8000-00000000000a';
// قواعد الشاشات كما يرجعها me() بعد بذرة D160 (السكرتير العام لا يرى الطلاب)
const R = { role_hidden_screens: { secretary: ['students'] } };
const B = 'c0000000-0000-4000-8000-00000000000b';

describe('can', () => {
  const global = { effective_permissions: [{ permission: 'centers.read', center_id: null }] };
  const scoped = { effective_permissions: [{ permission: 'circles.manage', center_id: A }] };

  it('صلاحية عامة تسري على أي مركز', () => {
    expect(can(global, 'centers.read')).toBe(true);
    expect(can(global, 'centers.read', B)).toBe(true);
  });
  it('صلاحية مركز تسري عليه فقط', () => {
    expect(can(scoped, 'circles.manage', A)).toBe(true);
    expect(can(scoped, 'circles.manage', B)).toBe(false);
  });
  it('بلا مركز: تكفي أي صلاحية في أي مركز (لإظهار الأزرار)', () => {
    expect(can(scoped, 'circles.manage')).toBe(true);
  });
  it('صلاحية غير موجودة', () => {
    expect(can(scoped, 'finance.pay')).toBe(false);
  });
});

describe('centersWith', () => {
  it('all للعامة', () => {
    expect(centersWith({ effective_permissions: [{ permission: 'p', center_id: null }] }, 'p')).toBe('all');
  });
  it('قائمة المراكز بلا تكرار', () => {
    const me = {
      effective_permissions: [
        { permission: 'p', center_id: A },
        { permission: 'p', center_id: A },
        { permission: 'p', center_id: B },
      ],
    };
    expect(centersWith(me, 'p')).toEqual([A, B]);
  });
  it('لا مراكز', () => {
    expect(centersWith({ effective_permissions: [] }, 'p')).toEqual([]);
  });
});

describe('screenHidden (D159)', () => {
  const m = (role: string) => ({ center_id: A, role });
  it('السكرتير العام وحده: شاشة الطلاب مخفية', () => {
    expect(screenHidden({ ...R, global_roles: ['secretary'], memberships: [] }, 'students')).toBe(true);
  });
  it('السكرتير مع دور آخر يرى الطلاب: تبقى ظاهرة', () => {
    expect(screenHidden({ ...R, global_roles: ['secretary', 'admin'], memberships: [] }, 'students')).toBe(false);
    expect(screenHidden({ ...R, global_roles: ['secretary'], memberships: [m('teacher')] }, 'students')).toBe(false);
  });
  it('بقية الأدوار والشاشات الأخرى لا تتأثر', () => {
    expect(screenHidden({ ...R, global_roles: ['academy_director'], memberships: [] }, 'students')).toBe(false);
    expect(screenHidden({ ...R, global_roles: ['secretary'], memberships: [] }, 'staff')).toBe(false);
    expect(screenHidden({ ...R, global_roles: [], memberships: [] }, 'students')).toBe(false);
  });
});

describe('studentsView (D159)', () => {
  const m = (role: string) => ({ center_id: A, role });
  it('السكرتير العام وحده لا يرى الطلاب', () => {
    expect(studentsView({ ...R, global_roles: ['secretary'], memberships: [] })).toBe('none');
  });
  it('السكرتير العام المعلم يرى طلاب حلقاته فقط', () => {
    expect(studentsView({ ...R, global_roles: ['secretary'], memberships: [m('teacher')] })).toBe('own');
  });
  it('السكرتير مع دور إداري آخر، وبقية الأدوار: الشاشة كاملة', () => {
    expect(studentsView({ ...R, global_roles: ['secretary'], memberships: [m('center_supervisor')] })).toBe('full');
    expect(studentsView({ ...R, global_roles: ['admin'], memberships: [] })).toBe('full');
    expect(studentsView({ ...R, global_roles: [], memberships: [m('teacher')] })).toBe('full');
  });
});

describe('قواعد الشاشات من القاعدة (D160)', () => {
  const m = (role: string) => ({ center_id: A, role });
  it('الاستثناء الفردي يغلب الأدوار', () => {
    expect(studentsView({ ...R, user_screens: { students: false }, global_roles: ['secretary'], memberships: [] })).toBe('full');
    expect(screenHidden({ ...R, user_screens: { finance: true }, global_roles: ['secretary'], memberships: [] }, 'finance')).toBe(true);
    expect(studentsView({ user_screens: { students: true }, global_roles: [], memberships: [m('teacher')] })).toBe('none');
  });
  it('بلا قواعد (قبل الهجرة) لا يُخفى شيء', () => {
    expect(screenHidden({ global_roles: ['secretary'], memberships: [] }, 'students')).toBe(false);
    expect(screenHidden({ ...R, global_roles: ['secretary'], memberships: [] }, null)).toBe(false);
  });
});
