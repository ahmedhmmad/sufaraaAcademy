// SEC-27: مفتاح service_role لا يظهر إلا في admin-client.ts، ولا في أي ملف قد يصل للمتصفح.
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join, relative, sep } from 'node:path';
import { describe, expect, it } from 'vitest';

const ROOT = join(__dirname, '..', '..');
const SKIP_DIRS = new Set(['node_modules', '.next', 'coverage']);

function walk(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    if (SKIP_DIRS.has(name)) return [];
    const p = join(dir, name);
    return statSync(p).isDirectory() ? walk(p) : [p];
  });
}

const sources = walk(ROOT).filter((f) => /\.(ts|tsx|mjs|js)$/.test(f) && !/\.test\.ts$/.test(f));

describe('حارس service_role', () => {
  it('اسم المتغير SERVICE_ROLE لا يظهر إلا في admin-client.ts', () => {
    const offenders = sources
      .filter((f) => readFileSync(f, 'utf8').includes('SERVICE_ROLE'))
      .map((f) => relative(ROOT, f).split(sep).join('/'));
    expect(offenders).toEqual(['lib/server/admin-client.ts']);
  });

  it('admin-client.ts لا يُستورد إلا من lib/server و app/api', () => {
    const importers = sources
      .filter((f) => /admin-client['"]/.test(readFileSync(f, 'utf8')))
      .map((f) => relative(ROOT, f).split(sep).join('/'));
    for (const f of importers) expect(f.startsWith('lib/server/') || f.startsWith('app/api/')).toBe(true);
  });

  it('لا ملف في مكونات العميل ("use client") يستورد lib/server', () => {
    const offenders = sources.filter((f) => {
      const text = readFileSync(f, 'utf8');
      return /^['"]use client['"]/m.test(text) && /lib\/server/.test(text);
    });
    expect(offenders).toEqual([]);
  });

  it('لا مفتاح بصيغة NEXT_PUBLIC فيه service', () => {
    const bad = sources.filter((f) => /NEXT_PUBLIC_[A-Z_]*SERVICE/.test(readFileSync(f, 'utf8')));
    expect(bad).toEqual([]);
  });
});
