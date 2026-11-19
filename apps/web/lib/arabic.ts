// توحيد كتابة الأسماء العربية للمقارنة (spec/47، D129): «إسلام» = «اسلام»، «أحمد» = «احمد».
// يطابق private.norm_ar_name في قاعدة البيانات حرفاً بحرف (اختبار arabic.test.ts). الاسم يُعرض كما كُتب.
const DIACRITICS = /[\u064B-\u0652\u0670\u0640]/g;
const MAP: Record<string, string> = { 'أ': 'ا', 'إ': 'ا', 'آ': 'ا', 'ٱ': 'ا', 'ة': 'ه', 'ى': 'ي', 'ؤ': 'و', 'ئ': 'ي' };

export function normalizeArabic(s: string | null | undefined): string {
  return (s ?? '')
    .replace(DIACRITICS, '')
    .replace(/[أإآٱةىؤئ]/g, (c) => MAP[c]!)
    .replace(/\s+/g, ' ')
    .replace(/(^| )(عبد|ابو|ابي) /g, '$1$2')
    .trim();
}

/** هل يحتوي النص على المبحوث عنه بعد التوحيد (للتصفية في القوائم) */
export function arabicIncludes(text: string | null | undefined, query: string | null | undefined): boolean {
  const q = normalizeArabic(query).toLowerCase();
  return !q || normalizeArabic(text).toLowerCase().includes(q);
}
