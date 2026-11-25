import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { APK_NAME, appDownload } from './app-download';

describe('تطبيق المعلم للتنزيل (D172)', () => {
  let dir = '';
  afterEach(() => dir && rmSync(dir, { recursive: true, force: true }));

  it('بلا ملف: null فلا يظهر الزر', () => {
    dir = mkdtempSync(join(tmpdir(), 'app-'));
    expect(appDownload(dir)).toBeNull();
    expect(appDownload(join(dir, 'missing'))).toBeNull();
  });
  it('ملف فارغ: null', () => {
    dir = mkdtempSync(join(tmpdir(), 'app-'));
    writeFileSync(join(dir, APK_NAME), '');
    expect(appDownload(dir)).toBeNull();
  });
  it('الملف والإصدار والحجم', () => {
    dir = mkdtempSync(join(tmpdir(), 'app-'));
    writeFileSync(join(dir, APK_NAME), 'PK1234');
    writeFileSync(join(dir, 'app.json'), JSON.stringify({ version: '0.5.0' }));
    expect(appDownload(dir)).toMatchObject({ version: '0.5.0', size: 6 });
  });
  it('إصدار بصيغة غير صالحة يُهمل ويبقى الملف', () => {
    dir = mkdtempSync(join(tmpdir(), 'app-'));
    writeFileSync(join(dir, APK_NAME), 'PK');
    writeFileSync(join(dir, 'app.json'), '{"version":"<b>x</b>"}');
    expect(appDownload(dir)).toMatchObject({ version: null, size: 2 });
  });
});
