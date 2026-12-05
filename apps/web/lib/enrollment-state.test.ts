import { describe, expect, it } from 'vitest';
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { attendanceBlocked, enrollmentStateKey } from './enrollment-state';

describe('حالة التسجيل', () => {
  it('المتوقف إجازةً والمنقطع محجوبان، والمتقطّع والمسجّل لا', () => {
    expect(attendanceBlocked({ attendance_state: 'lapsed' })).toBe(true);
    expect(attendanceBlocked({ attendance_state: 'paused', pause_reason: 'temporary' })).toBe(true);
    expect(attendanceBlocked({ attendance_state: 'paused', pause_reason: 'intermittent' })).toBe(false);
    expect(attendanceBlocked({})).toBe(false);
    expect(enrollmentStateKey({ attendance_state: 'paused' })).toBe('paused/intermittent');
  });
});

/** فشلت صفحة اليوم في الإنتاج لأن صفحة خادم استدعت attendanceBlocked المُصدَّرة من ملف 'use client'. */
describe('استيراد ملفات المكوّنات العميلة', () => {
  const root = join(__dirname, '..');
  const walk = (d: string): string[] =>
    readdirSync(d).flatMap((n) => {
      if (n === 'node_modules' || n === '.next') return [];
      const p = join(d, n);
      return statSync(p).isDirectory() ? walk(p) : /\.tsx?$/.test(n) && !/\.test\.tsx?$/.test(n) ? [p] : [];
    });
  // الموجّه 'use client' هو أول سطر غير فارغ وغير تعليق
  const isClient = (src: string) => {
    const first = src.split('\n').map((l) => l.trim()).find((l) => l && !l.startsWith('//'));
    return /^['"]use client['"]/.test(first ?? '');
  };

  it('ملف خادم لا يستورد من ملف عميل إلا أسماء تبدأ بحرف كبير (مكوّنات) أو أنواعاً', () => {
    const sources = new Map(['app', 'components', 'lib'].flatMap((d) => walk(join(root, d))).map((f) => [f, readFileSync(f, 'utf8')] as const));
    const clientModules = new Set<string>();
    for (const [f, src] of sources) {
      if (!isClient(src)) continue;
      const rel = f.slice(root.length + 1).replace(/\\/g, '/').replace(/\.tsx?$/, '');
      clientModules.add(`@/${rel}`);
    }
    const bad: string[] = [];
    for (const [f, src] of sources) {
      if (isClient(src)) continue;
      for (const m of src.matchAll(/import\s+(?!type\b)\{([^}]*)\}\s*from\s*'([^']+)'/g)) {
        if (!clientModules.has(m[2]!)) continue;
        for (const raw of (m[1] ?? '').split(',')) {
          const item = raw.trim();
          if (!item || item.startsWith('type ')) continue;
          const name = item.split(/\s+as\s+/)[0] ?? '';
          if (!/^[A-Z]/.test(name)) bad.push(`${f.slice(root.length + 1)}: ${name} من ${m[2]}`);
        }
      }
    }
    expect(bad).toEqual([]);
  });
});
