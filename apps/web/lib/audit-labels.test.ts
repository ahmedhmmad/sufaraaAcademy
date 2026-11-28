import { readdirSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';
import { AUDIT_ACTIONS, AUDIT_TABLES, actionLabel, formatValue, valueLines } from './audit-labels';

const dir = resolve(__dirname, '../../../supabase/migrations');
const sql = readdirSync(dir).filter((f) => f.endsWith('.sql')).map((f) => readFileSync(resolve(dir, f), 'utf8')).join('\n');

describe('تسميات سجل التعديلات (D197)', () => {
  it('لكل جدول مُدقَّق تسمية عربية', () => {
    const audited = [...sql.matchAll(/create trigger trg_audit\w*\s+after [^;]*? on public\.([a-z_]+)/gi)].map((m) => m[1] as string);
    expect(audited.length).toBeGreaterThan(50);
    expect([...new Set(audited)].filter((t) => !AUDIT_TABLES[t])).toEqual([]);
  });
  it('ولكل حدث مسمّى تسمية', () => {
    const events = [...sql.matchAll(/audit\.log\('([a-z_.]+)'/g)].map((m) => m[1] as string).filter((e) => !e.endsWith('_'));
    expect([...new Set(events)].filter((e) => !AUDIT_ACTIONS[e])).toEqual([]);
    expect(actionLabel('admin_intent_roles.assign')).toContain('roles.assign');
  });
  it('عرض القيم', () => {
    expect(formatValue(null)).toBe('—');
    expect(formatValue(true)).toBe('نعم');
    expect(formatValue('2026-11-28')).toBe('2026/11/28');
    expect(formatValue('97000000-0000-0000-0000-000000000001')).toBe('#97000000');
  });
  it('التعديل قبل ← بعد، والحذف بالقيم السابقة', () => {
    expect(valueLines('update', { name: 'أ' }, { name: 'ب' })).toEqual([{ field: 'الاسم', before: 'أ', after: 'ب' }]);
    expect(valueLines('delete', { name: 'أ', version: 3 }, null)).toEqual([{ field: 'الاسم', before: 'أ' }]);
  });
});
