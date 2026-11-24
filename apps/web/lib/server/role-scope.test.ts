import { describe, expect, it } from 'vitest';
import { inScope, type RoleScope } from './role-scope';

const rows = [{ circle_id: 'a', center_id: 'x' }, { circle_id: 'b', center_id: 'x' }, { circle_id: 'c', center_id: 'y' }];

describe('نطاق الدور النشط', () => {
  it('بلا نطاق: كل الصفوف', () => expect(inScope(rows, null)).toHaveLength(3));
  it('المعلم: حلقاته فقط', () => {
    const s: RoleScope = { role: 'teacher', circles: [{ id: 'b', name: 'ب' }] };
    expect(inScope(rows, s)).toEqual([rows[1]]);
  });
  it('المشرف: مراكزه فقط', () => {
    const s: RoleScope = { role: 'center_supervisor', centerIds: ['x'] };
    expect(inScope(rows, s)).toEqual([rows[0], rows[1]]);
  });
});
