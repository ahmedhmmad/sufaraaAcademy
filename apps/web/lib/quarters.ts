// المقدار يُخزَّن بوحدة «ربع صفحة» (1 = 0.25 صفحة) بقيمة حرة (D104): تُقبل الكسور مثل 1.2 (= 0.3 صفحة).
// الأرباع أزرار مساعدة عند الإدخال فقط، وليست قيداً. ويُعرض المقدار صفحاتٍ بالعربية.
const REM = ['', 'ربع', 'نصف', 'ثلاثة أرباع'];

function pagesWord(n: number): string {
  if (n === 1) return 'صفحة';
  if (n === 2) return 'صفحتان';
  if (n >= 3 && n <= 10) return `${n} صفحات`;
  return `${n} صفحة`;
}

/** صفحات بكسر عشري مقروء (حتى منزلتين) بالأرقام الغربية المعتادة في الواجهة. */
function decimalPages(pages: number): string {
  const s = String(Math.round(pages * 100) / 100);
  return `${s} صفحة`;
}

export function formatQuarters(q: number): string {
  if (!Number.isFinite(q) || q < 0) return '—';
  if (!Number.isInteger(q)) return decimalPages(q / 4);
  const whole = Math.floor(q / 4);
  const rem = q % 4;
  if (whole === 0) return rem === 0 ? '0' : `${REM[rem]} صفحة`;
  return rem === 0 ? pagesWord(whole) : `${pagesWord(whole)} و${REM[rem]}`;
}

/** من حقل صفحات (أي رقم موجب، الكسور مقبولة) إلى وحدة الربع (3 منازل)؛ null إن لم يكن صالحاً. */
export function pagesToQuarters(input: string): number | null {
  const n = Number(input.trim().replace('٫', '.').replace(',', '.'));
  if (!Number.isFinite(n) || n <= 0) return null;
  const q = Math.round(n * 4 * 1000) / 1000;
  return q > 0 ? q : null;
}
