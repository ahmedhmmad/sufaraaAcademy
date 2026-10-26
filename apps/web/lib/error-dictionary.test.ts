import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import dictionary from './error-dictionary.json';
import { HTTP_STATUS, MESSAGE_AR, type ErrorCode } from './errors';

const MIGRATIONS = join(__dirname, '..', '..', '..', 'supabase', 'migrations');

function usedIn(pattern: RegExp): Set<string> {
  const out = new Set<string>();
  for (const f of readdirSync(MIGRATIONS).filter((x) => x.endsWith('.sql'))) {
    for (const m of readFileSync(join(MIGRATIONS, f), 'utf8').matchAll(pattern)) out.add(m[1]!);
  }
  return out;
}

describe('قاموس الأخطاء المشترك (M6)', () => {
  it('كل رمز خطأ تستخدمه القاعدة له حالة HTTP ورسالة عربية', () => {
    for (const code of usedIn(/raise_error\('([a-z_]+)'/g)) {
      expect(Object.keys(dictionary.codes), `الرمز ${code} غير معرَّف في القاموس`).toContain(code);
    }
  });

  it('كل سبب (details.reason) تستخدمه migrations له رسالة، إلا الأسباب الداخلية المعلنة', () => {
    const internal = new Set(dictionary.internal_reasons);
    const missing = [...usedIn(/'reason', '([a-z_:.]+)'/g)].filter((r) => !internal.has(r) && !(r in dictionary.reasons));
    expect(missing).toEqual([]);
  });

  it('رسائل غير فارغة، وحالات HTTP صحيحة، والمشتقات متسقة', () => {
    for (const [code, v] of Object.entries(dictionary.codes)) {
      expect(v.message.trim().length, code).toBeGreaterThan(0);
      expect(v.status).toBeGreaterThanOrEqual(400);
      expect(HTTP_STATUS[code as ErrorCode]).toBe(v.status);
      expect(MESSAGE_AR[code as ErrorCode]).toBe(v.message);
    }
    for (const [k, v] of Object.entries({ ...dictionary.reasons, ...dictionary.permissions })) expect(v.trim().length, k).toBeGreaterThan(0);
  });
});
