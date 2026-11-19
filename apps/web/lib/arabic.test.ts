import { describe, expect, it } from 'vitest';
import { arabicIncludes, normalizeArabic } from './arabic';

// الأمثلة نفسها في pgTAP (58_name_norm) لتبقى الدالتان متطابقتين
const CASES: [string, string][] = [
  ['إسلام', 'اسلام'], ['أحمد', 'احمد'], ['آمنة', 'امنه'], ['مُحَمَّد', 'محمد'], ['محـــمد', 'محمد'],
  ['عبد الرحمن  أبو زعنونة', 'عبدالرحمن ابوزعنونه'], ['مؤمن هائل', 'مومن هايل'], ['مصطفى', 'مصطفي'],
];

describe('توحيد الأسماء العربية', () => {
  it.each(CASES)('%s ← %s', (a, b) => expect(normalizeArabic(a)).toBe(b));
  it('البحث يتجاهل الهمزات والتاء المربوطة ومسافة «عبد»', () => {
    expect(arabicIncludes('إسلام محمد', 'اسلام')).toBe(true);
    expect(arabicIncludes('فاطمة', 'فاطمه')).toBe(true);
    expect(arabicIncludes('عبد الرحمن الحتو', 'عبدالرحمن')).toBe(true);
    expect(arabicIncludes('أحمد', 'محمود')).toBe(false);
    expect(arabicIncludes('أي شيء', '')).toBe(true);
  });
});
