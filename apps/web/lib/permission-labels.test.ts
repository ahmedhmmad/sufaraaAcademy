import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';
import { PERMISSION_GROUPS, PERMISSION_LABELS } from './permission-labels';
import { SCREENS, screenOfPath } from './screens';

const yaml = readFileSync(resolve(__dirname, '../../../docs/spec/permissions.yaml'), 'utf8');
const codes = [...yaml.matchAll(/code:\s*"?([a-z_.:]+)"?/g)].map((m) => m[1] as string);
// آخر تعريف لـ private.screen_codes() (D197 أضاف «audit»)
const migration = readFileSync(resolve(__dirname, '../../../supabase/migrations/20261128000014_audit_log_page.sql'), 'utf8');

describe('أسماء الصلاحيات (D160)', () => {
  it('لكل صلاحية في permissions.yaml اسم عربي ومجموعة', () => {
    expect(codes.length).toBeGreaterThan(100);
    const grouped = new Set(PERMISSION_GROUPS.flatMap((g) => g.codes));
    expect(codes.filter((c) => !PERMISSION_LABELS[c])).toEqual([]);
    expect(codes.filter((c) => !grouped.has(c))).toEqual([]);
  });
  it('ولا اسم لصلاحية غير موجودة', () => {
    expect(Object.keys(PERMISSION_LABELS).filter((c) => !codes.includes(c))).toEqual([]);
  });
});

describe('كتالوج الشاشات (D160)', () => {
  it('يطابق private.screen_codes() في الهجرة', () => {
    const sql = migration.match(/array\[([^\]]+)\]/)?.[1] ?? '';
    const dbCodes = [...sql.matchAll(/'([a-z_]+)'/g)].map((m) => m[1] as string);
    expect(dbCodes).toEqual(SCREENS.map((s) => s.code));
  });
  it('المسار إلى شاشته بأطول بادئة', () => {
    expect(screenOfPath('/correspondence')).toBe('correspondence');
    expect(screenOfPath('/correspondence/minutes')).toBe('archive');
    expect(screenOfPath('/students/abc')).toBe('students');
    expect(screenOfPath('/settings/workflows')).toBe('requests');
    expect(screenOfPath('/settings')).toBe('settings');
    expect(screenOfPath('/settings/permissions')).toBeNull();
    expect(screenOfPath('/')).toBeNull();
    expect(screenOfPath('/studentsx')).toBeNull();
    expect(screenOfPath('/audit-log')).toBe('audit');
  });
});
