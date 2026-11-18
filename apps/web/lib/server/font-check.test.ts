import { existsSync, readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { fontHasArabic } from './font-check';

const win = (f: string) => `C:/Windows/Fonts/${f}`;

describe('فحص الحروف العربية في ملف الخط (D124)', () => {
  it.runIf(existsSync(win('times.ttf')))('Times New Roman من Windows فيه العربية', () => {
    expect(fontHasArabic(readFileSync(win('times.ttf')))).toBe(true);
  });
  it.runIf(existsSync(win('cour.ttf')) || existsSync(win('consola.ttf')))('خط لاتيني بحت بلا عربية', () => {
    const f = existsSync(win('consola.ttf')) ? win('consola.ttf') : win('cour.ttf');
    expect(fontHasArabic(readFileSync(f))).toBe(false);
  });
  it('ملف ليس خطاً', () => expect(fontHasArabic(Buffer.from('not a font at all'))).toBe(false));
});
