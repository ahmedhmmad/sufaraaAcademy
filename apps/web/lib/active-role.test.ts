import { readFileSync } from 'node:fs';
import { TEACHER_PERMISSIONS } from './teacher-permissions';
import { describe, expect, it } from 'vitest';
import { resolveActiveRole, roleKeys, viewAsRole } from './active-role';

const both = { global_roles: ['hifz_supervisor'], memberships: [{ center_id: 'c1', role: 'teacher' }, { center_id: 'c1', role: 'center_supervisor' }, { center_id: 'c2', role: 'center_supervisor' }] };

describe('الدور النشط', () => {
  it('الأدوار بلا تكرار والأعلى رتبة أولاً', () => {
    expect(roleKeys(both)).toEqual(['hifz_supervisor', 'center_supervisor', 'teacher']);
  });
  it('الافتراضي الأعلى رتبة، والمحفوظ إن كان من أدواره', () => {
    expect(resolveActiveRole(both, undefined)).toBe('hifz_supervisor');
    expect(resolveActiveRole(both, 'teacher')).toBe('teacher');
    expect(resolveActiveRole(both, 'admin')).toBe('hifz_supervisor');
  });
  it('منظور المعلم يُبقي عضويات المعلم فقط', () => {
    const v = viewAsRole(both, 'teacher');
    expect(v.global_roles).toEqual([]);
    expect(v.memberships).toEqual([{ center_id: 'c1', role: 'teacher' }]);
    expect(v.available_roles).toHaveLength(3);
  });
  it('دور واحد: لا يتغير شيء', () => {
    const one = { global_roles: [], memberships: [{ center_id: 'c1', role: 'teacher' }] };
    expect(viewAsRole(one, 'teacher').memberships).toEqual(one.memberships);
  });
  it('قائمة صلاحيات المعلم مطابقة لـ permissions.yaml', () => {
    const y = readFileSync('../../docs/spec/permissions.yaml', 'utf8');
    const codes = [...y.matchAll(/code: ([\w.]+),(.*)/g)].filter((m) => /[ {,]T: /.test(m[2] ?? "")).map((m) => m[1] as string);
    expect([...TEACHER_PERMISSIONS]).toEqual(codes);
  });
});
