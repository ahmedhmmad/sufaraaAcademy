// المقدار يُخزَّن بالأرباع (ربع صفحة = 1) ويُعرض صفحاتٍ بالعربية.
const REM = ['', 'ربع', 'نصف', 'ثلاثة أرباع'];

function pagesWord(n: number): string {
  if (n === 1) return 'صفحة';
  if (n === 2) return 'صفحتان';
  if (n >= 3 && n <= 10) return `${n} صفحات`;
  return `${n} صفحة`;
}

export function formatQuarters(q: number): string {
  if (!Number.isInteger(q) || q < 0) return '—';
  const whole = Math.floor(q / 4);
  const rem = q % 4;
  if (whole === 0) return rem === 0 ? '0' : `${REM[rem]} صفحة`;
  return rem === 0 ? pagesWord(whole) : `${pagesWord(whole)} و${REM[rem]}`;
}

/** من حقل صفحات (مضاعفات 0.25 فقط) إلى أرباع؛ null إن لم يكن صالحاً. */
export function pagesToQuarters(input: string): number | null {
  const n = Number(input.trim().replace('٫', '.').replace(',', '.'));
  if (!Number.isFinite(n) || n <= 0) return null;
  const q = n * 4;
  return Number.isInteger(q) ? q : null;
}
